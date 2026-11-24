# Cheat sheet

Everything to revise the day before and the morning of the interview. Two kinds of material:

- **Part A, incidents we solved:** failures injected into the running platform and debugged step by step.
- **Part B, problems hit while building it:** real issues during setup. These answer "what challenges did you face while building this?"

Ten interview scenarios (next to run): [scenarios.md](scenarios.md).

Cross-questions are written by Claude (practice questions, not sourced from a real interview), unless marked otherwise.

**Final revision sheet (crisp, with ⭐ brownie points): [../revision.md](../revision.md).**

Question lists from outside, mapped to the lab: [question-map.md](question-map.md). Theory answers for the gaps: [theory-answers.md](theory-answers.md). Full plan: [../plan.md](../plan.md).

## Part A: incidents (drills)

| # | Incident | Area | Status |
|---|---|---|---|
| 01 | [Products missing: a service in CrashLoopBackOff](01-crashloop-bad-config.md) | Kubernetes troubleshooting | Guided ✅ |
| 02 | [Deploy stuck: CreateContainerConfigError, missing Secret key](02-createcontainerconfigerror-secret-key.md) | Kubernetes, secrets, rolling updates | Solo ✅ |
| 03 | [Tracing down: Tempo OOMKilled while completing a block](03-tempo-oomkilled-block.md) | Kubernetes memory, StatefulSets, observability | Guided ✅ |

## Part B: build problems (setup learnings)

Full write-ups: [interview-stories.md](../interview-stories.md).

| # | Problem | Area | One-line lesson |
|---|---|---|---|
| 1 | Terraform used the wrong AWS profile from the shell | Terraform, AWS auth | Pin the profile explicitly; never trust inherited env vars |
| 2 | `aws login` credentials expired mid-apply | Terraform, AWS auth | Long jobs need a credential refresh path (`credential_process`) |
| 3 | Node group stuck: instance type not Free Tier eligible, Spot denied | EKS, EC2 | When a managed service hangs, read the layer below (ASG activity) |
| 4 | GitHub Actions OIDC AccessDenied | CI, IAM, OIDC | Read the real token `sub` in CloudTrail; GitHub now uses immutable IDs |
| 5 | Terraform scan: 5 findings | Security, IaC | Triage with reason + expiry date, don't silence |
| 6 | `profiles: null` would crash the collector's chart | Helm | Render with `helm template` before GitOps applies |
| 7 | Stuck node group blocked every apply | EKS, Terraform | Know how to free a stuck managed resource without editing state |
| 8 | Karpenter IAM policy over the size limit → Helm timeout | IAM, Helm, Terraform | A Helm timeout is a symptom; `terraform import` after partial failure |
| 9 | Karpenter AccessDenied on Pricing API | Karpenter, AWS SCP | Check impact before fixing every log error |
| 10 | Collector rejected exporters I'd "removed" with null | OTel, Helm | Helm nulls in subcharts leave empty blocks; check rendered config |
| 11 | Mimir permission denied; StatefulSet wouldn't roll out the fix | Kubernetes, security context | Non-root needs writable volumes; a StatefulSet can wedge on a broken pod |
| 12 | Grafana chart broke on an alert annotation | Helm, Grafana | Two template engines on one string: know which runs first |
| 13 | Collector DaemonSet pod couldn't fit on a full node | Scheduling, Karpenter | Node agents need a PriorityClass; Karpenter can't help pinned pods |
| 14 | Alerts existed but would never reach anyone | Observability | An alert you haven't seen fire is an assumption |
