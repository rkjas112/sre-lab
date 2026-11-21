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
