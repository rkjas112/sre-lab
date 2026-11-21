# Interview stories from the build

Real problems hit while building this lab, in the order they happened. Each one: what happened, how it was found,
the fix, and the takeaway. Practise each as a 2-minute STAR answer after the setup is complete.

## 1. Terraform picked up the wrong AWS profile from the shell
- **What happened:** the shell had `AWS_PROFILE` set to another account's profile. The Makefile used `?=`, so the shell value won.
- **Found by:** Terraform printed an `InvalidClientTokenId` error, and the echoed command showed the other profile.
- **Fix:** hard-set the profile in the Makefile (`:=`), and name the profile explicitly in every `$(shell ...)`.
- **Takeaway:** never let ambient credentials decide which account a tool touches; pin it in code.

## 2. Terraform can't read `aws login` sessions, and the credentials expire mid-apply
- **What happened:** a snapshot of the short-lived credentials had 6 minutes left, but an EKS apply takes about 15.
- **Fix:** a repo-local profile with `credential_process`, so Terraform asks the CLI for fresh credentials whenever they expire. No long-lived keys, and `~/.aws/config` is untouched.
- **Takeaway:** short-lived credentials need a refresh path for long-running jobs.

## 3. Free plan: only Free Tier instance types, and no Spot
- **What happened:** the EKS node group sat in CREATING. The Auto Scaling activity showed `InvalidParameterCombination: instance type not eligible for Free Tier`.
- **Found by:** EKS showed no error; the evidence was one layer down, in the Auto Scaling group's activity history.
- **Fix:** system nodes became c7i-flex.large. Karpenter runs on-demand on m7i-flex.large / c7i-flex.large only. Spot dry runs return `UnauthorizedOperation`.
- **Takeaway:** a "passing" dry run can test the wrong thing (CreateFleet passed, but the real launch path failed). When a managed service hangs, read the layer below it.

## 4. GitHub Actions OIDC: AccessDenied on AssumeRoleWithWebIdentity
- **What happened:** the trust policy expected `repo:rkjas112/sre-lab:ref:refs/heads/main`.
- **Found by:** CloudTrail's AssumeRoleWithWebIdentity event showed the real subject, `repo:rkjas112@304647394/sre-lab@1466387691:ref:refs/heads/main`.
- **Fix:** GitHub now issues immutable subjects that include the numeric owner and repo IDs. The trust policy was updated to match.
- **Takeaway:** the IDs stop a deleted-and-recreated repo with the same name from inheriting cloud access. Debug OIDC by reading the token claims in CloudTrail, not by guessing.

## 5. Terraform security scan: 5 findings, triaged instead of silenced
- **Findings:** public EKS endpoint, internet-facing ALB, HTTP listener, unrestricted node egress, S3 without a customer-managed KMS key.
- **Fix:** each one is in `.trivyignore.yaml` with the compensating control, the production fix and an expiry date, so it gets reviewed again.
- **Takeaway:** a scanner gate is only useful if accepted risk is explicit, justified and time-boxed.

## 6. A Helm values change that would have crashed the OpenTelemetry collector
- **What happened:** `profiles: null` in the collector pipelines made the chart fail with `index of untyped nil`. The CI bot's `yq` edit also reshaped the file.
- **Found by:** running `helm template` locally before Argo CD ever synced it.
- **Fix:** replaced the null with an explicit `profiles: { exporters: [debug] }`.
- **Takeaway:** render and diff Helm output in CI before GitOps applies it, and be careful with automated YAML edits.

## 7. A node group stuck in CREATING blocked every apply
- **What happened:** the failed t3.medium node group (story 3) stayed in CREATING, so Terraform could neither update nor replace it.
- **Fix:** `aws eks delete-nodegroup` works even while it's CREATING. After it was gone, a fresh apply created the c7i-flex group.
- **Takeaway:** know how to get out of a stuck managed resource without hand-editing Terraform state.

## 8. Karpenter's IAM policy was too big, and Helm then timed out
- **What happened:** `helm_release.karpenter` timed out. The real error was earlier: `LimitExceeded`, because the controller policy is ~7 KB and a managed policy is capped at 6,144 characters. Without IAM, the controller pods couldn't become ready.
- **Fix:** `enable_inline_policy = true` (inline role policies allow 10,240). The release then hit "cannot re-use a name", because the failed release already existed in the cluster, so I ran `terraform import helm_release.karpenter kube-system/karpenter` and applied cleanly.
- **Takeaway:** a Helm timeout is usually a symptom; look at why the pods aren't ready. After a partial failure, bring the real object into state instead of deleting it.

## 9. Karpenter logs AccessDenied on the Pricing API
- **What happened:** `pricing:GetProducts` is denied by the free plan's SCP.
- **Decision:** harmless. Karpenter falls back to its built-in static prices, which only affects choosing between instance types.
- **Takeaway:** not every error in a log needs fixing; check the impact before acting.

## 10. The OTel collector rejected exporters I had "removed"
- **What happened:** the collector DaemonSet crashed with `otlp_grpc/jaeger: requires a non-empty "endpoint"`, and every app's telemetry was refused at port 4317.
- **Root cause:** setting the chart's default exporters to `null` in a subchart's values doesn't delete them; it leaves empty blocks, which fail validation.
- **Fix:** gave them inert placeholder endpoints and left them out of all pipelines (an exporter not in a pipeline never starts). Verified with `helm template` on the agent's ConfigMap, not only the relay's.
- **Takeaway:** Helm's null-deletion is unreliable across subcharts; check the rendered config, and look at which component (agent vs gateway) actually runs.

## 11. Mimir couldn't start: permission denied on its activity file
- **What happened:** `failed to create activity file: open ./metrics-activity.log: permission denied`. Mimir runs as a non-root user, and its working directory isn't writable.
- **Fix:** first `-activity-tracker.filepath=/data/...`, which only moved the crash to the next relative path (`./data-ruler/`). The real fix was `workingDir: /data`, so every relative path lands on the PVC.
- **Second problem:** the fixed spec didn't roll out. A StatefulSet won't replace a pod that is crashlooping on the old revision, so the pod had to be deleted by hand.
- **Takeaway:** running as non-root means every path a process writes must be a volume. A StatefulSet rollout can wedge on a broken pod.

## 12. Grafana's Helm chart broke on an alert annotation
- **What happened:** the Grafana app failed to render: `error calling tpl: cannot parse template`. The chart runs alert rules through Helm's `tpl`, and `{{ $labels.service }}` is Grafana's template syntax, not Helm's.
- **Fix:** plain text in the summary (escaping with `{{ "{{" }}` also works).
- **Takeaway:** two template engines on one string; know which one evaluates first.

## 13. The collector DaemonSet couldn't fit on a full node
- **What happened:** one collector pod was Pending: `Insufficient memory`. A DaemonSet pod is pinned to its node, so Karpenter can't help by adding a new node.
- **Fix:** a `node-agent` PriorityClass. The scheduler preempted a lower-priority app pod, and Karpenter added a node for that evicted pod.
- **Takeaway:** node agents need a priority class (or reserved headroom), or they're the first thing missing when nodes get busy.

## 14. The alerts existed, but nobody would ever have been told
- **What happened:** after drills 01 and 02 I checked whether alerting had warned us. It hadn't. The contact point was Grafana's placeholder (`example@email.com`, no SMTP), so no alert could leave Grafana. Two SLO rules were in NoData: they queried Tempo's `traces_spanmetrics_*` with label `service`, but the live series were the collector's `traces_span_metrics_*` with label `service_name`. And the restart rule could never catch drill 02, because a pod stuck in CreateContainerConfigError never restarts.
- **Fix:** Gmail SMTP with an app password stored in Secrets Manager (created by hand, never in Git or Terraform state) → External Secrets → Grafana; contact point and routing provisioned from Git, recipient read from the Secret. SLO queries moved to the live metric names. New rules: container stuck waiting, rollout stuck (more pods than desired for 10 min), node not ready.
- **Second gotcha:** the new container-waiting rule sat in Pending forever on a crashlooping pod: between restarts the container is briefly Running, the waiting series disappears and the `for` timer resets. Fixed with `max_over_time(...[5m])`.
- **Proof:** within minutes the new rule caught a real, unnoticed incident (tempo-0 in CrashLoopBackOff) and the email arrived at 20:33.
- **Takeaway:** an alert you haven't seen fire is an assumption. Test alerts by breaking things, and alert on symptoms (rollout stuck, container waiting) as well as on restarts.
