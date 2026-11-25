# Runbooks

One per alert rule; each rule's `runbook_url` points here. Format: what it means, first checks, mitigate, escalate.

- [Error budget burning fast (14.4x)](slo-fast-burn.md) (page)
- [Error budget burning (6x)](slo-slow-burn.md) (page)
- [Error budget on track to run out](slo-budget-ticket.md) (ticket)
- [Checkout p95 latency above 1s](checkout-latency-p95.md) (ticket)
- [Container stuck waiting](container-waiting.md) (page)
- [Service has no ready endpoints](service-no-endpoints.md) (page)
- [Public site errors (CloudFront / ALB 5xx)](edge-5xx.md) (page, two rules)
- [Pods stuck Pending](pods-pending.md) (ticket)
- [Deployment rollout stuck](rollout-stuck.md) (page)
- [Argo CD app Degraded](argocd-app-degraded.md) (page)
- [Argo CD app not syncing](argocd-sync-failing.md) (ticket)
- [Container restarting repeatedly](pod-restarts.md) (ticket)
- [Autoscaler not scaling / pinned at max](hpa.md) (ticket)
- [Pods scheduled but never start](pod-stuck-creating.md) (ticket)
- [Drain stuck / PDB allows no evictions](pdb-blocks-drain.md) (ticket)
- [StatefulSet not ready / rollout stuck](statefulset-stuck.md) (ticket)
- [Node not Ready](node-not-ready.md) (page)
- [Observability component down](telemetry-target-down.md) (page)
- [No traces arriving](telemetry-no-spans.md) (page)
- [No logs arriving from the shop](telemetry-no-logs.md) (page)
