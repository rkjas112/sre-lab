# Ten scenarios for the interview

Ten drills, picked so that together they cover most of what a DevOps/SRE round asks. Each one runs on the lab as it is today. Only #5 needs new code: a Terraform module and a plan-on-PR workflow.

Rules for every drill, the same as drills 01–03:
- I get the symptom only, the way a user or an alert would report it.
- Hints come one at a time, and only when I ask.
- Afterwards: root cause, fix, prevention, and a 2-minute STAR story, added to `revision.md`.

The order below is the order of the list. The run order is at the bottom.

Cost: the cluster costs about $0.80 an hour while it is up. Plan on roughly 15 cluster-hours for all ten, about $12–15. Run `make down` at the end of the day.

Practice questions in this file are Claude's, not sourced.

---

## 1. Kubernetes networking: "Checkout is broken"

- **Symptom:** checkout fails with `no such host` or `context deadline exceeded`.
- **Inject:** apply a default-deny NetworkPolicy to the shop namespace. It blocks egress, including DNS on port 53.
- **Debug path:**
  1. `kubectl get endpoints` (the Service still has endpoints).
  2. `kubectl exec` into a pod and run `nslookup cart` (fails).
  3. `nslookup` with the CoreDNS pod IP (also fails, so this is egress, not CoreDNS).
  4. `kubectl get netpol`.
- **Fix:** allow egress to kube-dns on 53/UDP and TCP, then allow the specific service-to-service ports.
- **Concepts:** the path Service → EndpointSlice → kube-proxy/iptables, CoreDNS and `ndots`, NetworkPolicy being additive allow-lists, the VPC CNI's network policy agent.
- **Push it further (senior):** After the fix, DNS still fails *intermittently* under load (5 s stalls). Causes: `ndots:5` turns one lookup into 4–5 queries, plus a conntrack race on UDP. Fix: NodeLocal DNSCache, an FQDN with a trailing dot or a lower `ndots`, and the CoreDNS autoscaler. The senior signal is explaining why it's intermittent.
- **GCP bridge:** GKE Dataplane V2 (Cilium/eBPF) enforces NetworkPolicy; DNS is kube-dns or Cloud DNS for GKE; VPC firewall rules play the role of security groups.
- **Cross-question:** "DNS works from the node but not from the pod. Why?"

## 2. Kubernetes 502: "Users get 502 during every deploy"

- **Symptom:** a burst of 502s at CloudFront while frontend-proxy rolls out.
- **Inject:** roll out frontend-proxy with no preStop sleep, a short grace period and `maxUnavailable` > 0, while the load generator runs.
- **Debug path:**
  1. CloudWatch: CloudFront 5xx vs ALB `HTTPCode_ELB_502` vs `HTTPCode_Target_5xx`.
  2. ALB target health during the rollout.
  3. `kubectl get events`.
  4. Line up the times: a pod is killed while the ALB still sends traffic to it.
- **Fix:** add a preStop `sleep` longer than the ALB deregistration delay, a readiness probe, `maxUnavailable: 0`, a PDB, and the ALB pod readiness gate.
- **Concepts:** 502 vs 503 vs 504 (bad upstream response, no healthy target, timeout), why endpoint removal and SIGTERM race each other, TargetGroupBinding in IP mode.
- **Push it further (senior):** 502s with **no deploy at all**, a few per hour. Cause: an idle-timeout mismatch. The ALB idle timeout (60 s) is longer than Envoy's upstream keep-alive, so the ALB reuses a connection the backend already closed. Rule: the backend keep-alive must be longer than the LB idle timeout. Proven from ALB access logs (`elb_status_code=502`, `target_status_code=-`).
- **GCP bridge:** GKE Ingress creates a Google Cloud external Application Load Balancer with NEGs (container-native load balancing), so pods are targets directly; the 502 comes from the GFE; draining is set with `BackendConfig` `connectionDraining`.
- **Cross-question:** "Which layer returned the 502, and how do you prove it?"

## 3. Kubernetes stateful: "Postgres won't come back after node maintenance"

- **Symptom:** the Postgres pod stays Pending after its node is drained.
- **Inject:** cordon and drain Postgres's node. Make sure no node is left in that AZ (a nodeSelector or a NodePool AZ limit).
- **Debug path:**
  1. `kubectl describe pod`: `volume node affinity conflict`.
  2. `kubectl get pv -o yaml`: the zone label.
  3. The StorageClass `volumeBindingMode`.
- **Fix:** get a node in the volume's AZ back (Karpenter's NodePool zones). Long term, use topology-aware design, or replicas with a backup and restore path.
- **Concepts:** an EBS volume lives in one AZ, WaitForFirstConsumer, StatefulSet identity, why a stateful workload limits rescheduling.
- **Push it further (senior):** "Now make it survive an AZ loss with RPO near zero." Options: a VolumeSnapshot schedule (RPO = interval), streaming replication to a replica in another AZ (CloudNativePG / Patroni), or managed RDS Multi-AZ. Time a real snapshot restore: an untested backup isn't a backup.
- **GCP bridge:** Persistent Disk is zonal too, with the same volume node affinity; a regional PD replicates across 2 zones, so the pod can move zones.
- **Cross-question:** "How would you make this survive losing an AZ?"

## 4. LGTM + CloudWatch: "Checkout errors are burning the SLO"

- **Symptom:** the checkout SLO alert email arrives.
- **Inject:** turn on the demo's `paymentFailure` flag in flagd, at a partial rate.
- **Debug path (the incident flow):**
  1. Alert → Mimir: the RED panel shows the error rate climbing on checkout.
  2. Click an exemplar, or search Tempo for `status=error` on checkout. The waterfall shows the failing span is payment's `Charge`, not checkout itself.
  3. Trace-to-logs: Loki filtered on the same `trace_id` shows the payment error message.
  4. CloudWatch: are users actually hurt? Check ALB 5xx and `TargetResponseTime`, and look for WAF blocks (rule them out).
- **Fix:** turn the flag off. Prevention: a burn-rate alert instead of a static threshold, and a runbook link in the alert.
- **Concepts:**
  - How tracing works: OTel SDK → `traceparent` header propagation → spans → OTel collector → Tempo.
  - Head vs tail sampling.
  - Span metrics feed RED.
  - Exemplars link a metric to a trace.
  - Which data lives where: LGTM inside the cluster, CloudWatch for AWS-managed layers (CloudFront, WAF, ALB, EKS control plane).
- **Push it further (senior):** Errors only hit **1% of users** and the 10% head sampling dropped every error trace. Fix: tail sampling in the collector (keep 100% of errors and slow traces, sample the rest). Also add a deploy annotation to the Grafana panel so "what changed?" is answered in one glance.
- **GCP bridge:** Google Cloud Observability (Cloud Trace, Logging, Monitoring) and Managed Service for Prometheus; OTel and LGTM work the same; the CloudWatch role (LB, Cloud Armor logs) is Cloud Monitoring plus Cloud Logging.
- **Cross-question:** "The metric is red but the trace looks fine. What's going on?" (Sampling.)

### 4b. Run it as a client incident (managed-services layer)

Pythian-style framing: "A client's production is down at 2 AM. Walk me through it." Claude plays the client and the interviewer. This framing is my judgement from the role type, not a sourced question.

- **First 5 minutes:**
  - Acknowledge the page.
  - Open an incident channel or ticket.
  - Set a severity from impact: checkout failing for all users is SEV1; a partial failure is SEV2.
  - Name roles, even if I'm the only one: incident commander, then whoever does comms.
- **First client message, within 15 minutes.** It's facts only: no cause guesses, no blame, and always a next-update time.
  > We're aware checkout is failing for some customers since 02:10. We're investigating and will update you by 02:40 or sooner.
- **Updates every 30 minutes,** even when nothing changed. Each one covers:
  - Current impact.
  - What we've ruled out.
  - The next step.
  - The next update time.
- **Mitigate before root cause:** roll back, flip the flag, or scale out. Restore service first; find the cause after.
- **Escalate when:**
  - There's no progress within the time-box (say 30 minutes).
  - Data loss or a security issue is possible.
  - The fix needs a change the client must approve.
- **Resolution message:**
  - What the impact was.
  - When it was resolved.
  - What we did.
  - That a postmortem will follow (with a date).
- **Blameless postmortem, one page:**
  - Timeline.
  - Impact (users and minutes, error budget used).
  - Root cause and contributing factors (why the alert or the guardrails didn't catch it sooner).
  - Action items, each with an owner and a date.
- **Practice:** say the first message and one update out loud. Write the postmortem for this drill in 10 minutes.
- **Cross-question:** "The client's manager calls you mid-incident and demands an ETA. What do you say?" (Honest: what we know, what we're doing, the next update time. Never a guessed fix time.)

## 5. Terraform: drift, then "how fast can you stand up a new cluster?"

- **Symptom:** someone opened port 22 on a security group in the console. The next plan shows a change.
- **Inject:** add the rule by hand in the console.
- **Debug path:**
  1. `terraform plan`: the diff.
  2. CloudTrail `AuthorizeSecurityGroupIngress`: who changed it, and when.
  3. Decide: revert it (apply), or adopt it (an `import` block).
- **Then, reuse:**
  1. Pull the cluster code into `modules/eks-cluster` with per-env inputs, using `moved` blocks so nothing is recreated.
  2. A new env is then a small `main.tf` plus tfvars.
  3. Add a GitHub Actions workflow: `plan` on the PR, with the output posted as a comment; `apply` on merge, behind an environment approval; OIDC, with no keys stored in GitHub.
  4. Time `make up` from zero and quote my real measured number.
- **Concepts:** state, refresh, inline vs separate SG rule resources (I2), `moved`/`import`/`state mv`, state locking, plan as the review artifact.
- **Cost note:** the module refactor and plan are free. Do not apply a second cluster: the account's vCPU quota is 16.
- **Push it further (senior):** `apply` fails halfway (an API throttle or an expired credential), and the state lock is left held. Safe recovery: confirm nobody is running, `force-unlock` the lock ID, re-plan (Terraform resumes from state; it doesn't redo finished resources). Plus: prove the module refactor is a zero-diff plan in CI before merging.
- **GCP bridge:** Same Terraform, `google` provider; state in a GCS bucket (locking built in); "who changed it" comes from Cloud Audit Logs; GitHub reaches GCP through Workload Identity Federation instead of AWS OIDC.
- **Cross-question:** "Plan shows a destroy and recreate after your refactor. What did you miss?"

## 6. GitOps + CI/CD: "A bad release went out. Roll it back."

- **Symptom:** after a merge, product-catalog returns errors.
- **Inject:** push a broken change to `src/product-catalog`.
- **Follow it end to end:**
  1. `build.yaml`: buildx → Trivy (fails on fixable CRITICAL) → OIDC role → ECR push by digest (immutable tags, scan on push).
  2. A bot commits `repo@digest` into `gitops/shop/values.yaml`.
  3. Argo CD's multi-source Helm app syncs and Kubernetes rolls out.
- **Fix:** `git revert` the values commit and let Argo CD sync it back. Compare with an Argo CD history rollback, and explain why Git stays the source of truth.
- **Bonus:** `kubectl edit` the deployment, and watch self-heal undo it (C6).
- **Concepts:**
  - Push vs pull deploys.
  - Why a digest beats a tag.
  - The OIDC trust is scoped to repo and branch.
  - ECR repository policy.
  - Optional: image signing (cosign) with admission verification, as "how I'd add it".
- **Push it further (senior):** "Your CI role is compromised. What's the blast radius?" Tighten the OIDC trust to `main` plus a GitHub environment, push-only on these ECR repos, no cluster access. Then promotion dev → prod by digest (same image, different values), with an approval gate on prod.
- **GCP bridge:** Artifact Registry instead of ECR, GitHub → GCP through Workload Identity Federation, Argo CD identical; signing is enforced with Binary Authorization.
- **Cross-question:** "Why doesn't the cluster have credentials to your CI, or CI to your cluster?"

## 7. Security: "The pod gets AccessDenied"

- **Symptom:** a workload logs `AccessDenied` reading S3 or Secrets Manager.
- **Inject:** break the Pod Identity association: wrong service account or namespace, or a policy missing one action.
- **Debug path:**
  1. Pod logs.
  2. `aws eks list-pod-identity-associations`.
  3. CloudTrail: the `AccessDenied` event shows the role and the action.
  4. IAM policy simulator.
- **Fix:** correct the association or policy in Terraform, not the console.
- **Concepts:**
  - Pod Identity vs IRSA (trust policy, audience, the SA annotation).
  - Least privilege.
  - ESO pulls secrets so none sit in Git.
  - The edge: the ALB only accepts CloudFront traffic.
  - WAF.
  - Trivy in CI.
  - Pod Security Standards (PSS) as "how I'd tighten".
- **Push it further (senior):** The scary variant: the association is missing and the call **succeeds**, because the SDK fell back to the node role's credentials via IMDS. Fix: IMDSv2 with hop limit 1 so pods can't reach the node role, a node role with no app permissions, and alerting on unexpected roles in CloudTrail.
- **GCP bridge:** Workload Identity Federation for GKE (Kubernetes SA → IAM principal) instead of Pod Identity; with nothing set, a pod uses the node's service account, which the GKE metadata server blocks; secrets come from Secret Manager via ESO or the Secret Manager CSI add-on.
- **Cross-question:** "Which AWS identity does a pod use if you configure nothing?" (The node role. That's why you block IMDS.)

## 8. Design + cost + autoscaling: "Traffic spike, and keep the bill down"

- **Symptom:** latency climbs during a load-generator flood.
- **Inject:** turn on the `loadGeneratorFloodHomepage` flag, or raise the load-generator users.
- **Watch:**
  1. The HPA scales frontend on CPU.
  2. New pods go Pending.
  3. Karpenter launches nodes up to the NodePool CPU limit of 10.
  4. The SLO panel shows whether quality held.
  5. Stop the load: consolidation removes the nodes.
- **Then discuss:**
  - Requests set from real usage (right-sizing).
  - The cap as a cost guardrail.
  - The WAF rate limit sheds abusive traffic before it costs compute.
  - Spot and Graviton on a paid account (blocked on the free plan).
  - Cost Explorer plus tags.
- **Concepts:** HPA math and its lag, cluster autoscaling vs pod autoscaling, PDBs during consolidation, the cost-vs-reliability trade-off said out loud.
- **Push it further (senior):** The spike outruns the 10-vCPU cap: pods stay Pending and the SLO burns. Senior answers: pre-scale before a known peak (KEDA cron), overprovisioning with low-priority pause pods so real pods preempt them instantly, PriorityClasses so checkout beats recommendation, and scaling on RPS or latency instead of CPU.
- **GCP bridge:** Cluster autoscaler with node auto-provisioning (or Autopilot) instead of Karpenter; Spot VMs; Cloud Armor rate limiting instead of the WAF rate rule.
- **Cross-question:** "The HPA wants more pods but nothing happens. Where do you look?"

## 9. User journey: "Walk me through one checkout"

- **No failure:** a single trace from Tempo plus edge logs, narrated end to end.
- **Path:**
  1. Browser → CloudFront and WAF → ALB, locked to CloudFront's prefix list and secret header.
  2. Envoy frontend-proxy → frontend.
  3. Checkout → cart (Valkey), product-catalog, currency, shipping, payment, email.
  4. Kafka → accounting and fraud-detection (async: a separate trace linked by a span link).
- **For each hop:** which signal proves it worked (CloudFront log, ALB metric, span, log line).
- **Concepts:** sync vs async boundaries, where latency is spent, where a failure on each hop would show up.
- **Push it further (senior):** "Traffic goes 10x. Which hop breaks first, and how do you know before it does?" Name the first bottleneck per hop (Postgres connections, Kafka partitions vs consumers, the Valkey single thread, the NAT for egress) and the metric that warns early.
- **GCP bridge:** Cloud CDN + Cloud Armor → global external Application Load Balancer → NEGs → pods. The rest of the hops are the same.

## 10. Linux: "The server is slow" / "The disk is full"

The two Linux patterns I've seen asked most often in interviews. This is a judgement, not a counted statistic.

- **Part A, high CPU:** turn on the demo's `adHighCpu` flag.
  1. On the node (SSM session): `uptime` (load average vs vCPUs).
  2. `top` / `htop`: which PID.
  3. `vmstat 1`: `us` vs `sy` vs `wa`, and the run queue.
  4. `pidstat`, then map the PID back to its container (`crictl ps`, cgroup).
  5. Compare with what `kubectl top` shows.
- **Part B, disk full but `du` disagrees:** a process writes a big file, then the file is deleted while the process still holds it open.
  1. `df -h` vs `du -sh`.
  2. `lsof +L1` shows the deleted file still held open.
  3. Fix: restart the process, or truncate the file via `/proc/<pid>/fd/<n>`.
- **Concepts:** load average vs CPU %, iowait, inodes (`df -i`), cgroup CPU throttling vs node CPU.
- **Push it further (senior):** The container is slow, but the **node's CPU is idle**. Cause: CFS throttling: the container hit its CPU limit. Proof: `container_cpu_cfs_throttled_periods_total` in Mimir, or `cpu.stat` in the cgroup. Fix: raise or remove the CPU limit and keep the request. This links Linux and Kubernetes, the classic senior crossover.
- **GCP bridge:** Same Linux; GKE nodes run Container-Optimized OS, reached with `gcloud compute ssh` (often over IAP), with `toolbox` for debug tools.
- **Cross-question:** "Load average is 20 but CPU is 10%. What's happening?" (Processes waiting on I/O, D state.)

---

## Run order (tomorrow)

1. **No cluster needed, do these first:** #9 narrated from the flow doc, and #5's module refactor plus plan workflow (plan only).
2. **Cluster up, in one sitting:** #4 → #1 → #2 → #7 → #6 → #8 → #3 → #10. The cheap flag drills come first; #3 (node drain) and #10 (node SSM) come last.
3. **Interview:** Fri 2026-11-27, 13:30 IST. `make down` the night before at the latest.
