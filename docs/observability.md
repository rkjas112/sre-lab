# Observability: what's built, how it fits, and how far it goes

The lab's observability stack is the LGTM stack plus profiling (Loki, Grafana, Tempo, Mimir, Pyroscope), all from Git.
This page covers the journey, the three collection layers, which alert catches which failure, and the maturity level reached.
The gaps, with production answers, are in [lab-vs-prod.md](lab-vs-prod.md).

## 1. The journey

| Stage | What existed | What was missing |
|---|---|---|
| Start (2026-11-21) | LGTM installed: one Alloy pod reading logs through the API server; 3 threshold alerts to one inbox | No SLOs, no runbooks, nothing watching the monitoring, single tenant, no hardening |
| Hardening (2026-11-24) | Alloy as a DaemonSet; collector in `telemetry-agents`; multi-tenancy; burn-rate SLO paging, page vs ticket routing; meta-monitoring; runbooks; Pod Security, NetworkPolicies, admission policy | No profiling, no cluster/env labels, no Pending or release alerts |
| Production patterns (2026-11-25) | Label contract on every signal; Pyroscope + eBPF profiler; Service overview dashboard (p50/p95/p99 + flame graph); Pending-pods, rollout-progress and Argo CD alerts; KSM scraped with `honor_labels` | See section 5 |

## 2. Three collection layers

```
 Layer        Collector                              Data                                     Answers
 ───────────  ─────────────────────────────────────  ───────────────────────────────────────  ─────────────────────────────
 1. App       OTel SDK in each service → collector   traces, RED metrics, app logs (OTLP)     which request, which span, how slow
 2. Node      DaemonSets: Alloy, collector,          pod log files, kubelet + cAdvisor,       is this node / container healthy,
              alloy-profiler (eBPF)                  CPU profiles                             which function burns CPU
 3. Cluster   kube-state-metrics (watches the EKS    object state: phase, conditions,         Pending pods, stalled rollouts,
              API server) + Argo CD controller       restarts, node Ready; app sync/health    did the release from Git land
 (4. AWS)     not in Grafana yet                     ALB 5xx, NAT, RDS (CloudWatch)           flagged: CloudWatch data source
```

The EKS control plane (API server, etcd, scheduler) is managed by AWS. It holds the objects but notifies no one.
kube-state-metrics is ours: it watches the API server and turns object state into metrics.

## 3. Which alert catches which failure

| Failure | Signal | Alert | Severity | Fires after |
|---|---|---|---|---|
| Errors rise (bad release, dependency down) | span metrics (layer 1) | `slo-fast-burn` / `slo-slow-burn` | page | ~5 min / ~30 min |
| Error budget slowly running out | span metrics | `slo-budget-ticket` | ticket | 6 h |
| Checkout slow | span-metric histograms | `checkout-latency-p95` | ticket | 5 min |
| CrashLoop, bad config, bad image | KSM (layer 3) | `container-waiting` | page | 3 min |
| Repeated restarts, OOMKilled | KSM + cAdvisor | `pod-restarts` | page | on the restart (count over a window) |
| Pods Pending (no node fits, Karpenter can't add one) | KSM | `pods-pending` | ticket | 10 min |
| Rollout stalled half-way (any cause) | KSM `Progressing=False` | `rollout-stuck` | page | progress deadline (10 min) + 1 min |
| Release rejected before any pod exists (bad manifest, admission denial) | Argo CD | `argocd-sync-failing` | ticket | 15 min |
| A managed app unhealthy | Argo CD | `argocd-app-degraded` | page | 10 min |
| Node lost | KSM | `node-not-ready` | page | 5 min |
| Telemetry broken (agent down, no spans, no logs) | the stack's own metrics | `telemetry-*` | page | 5–10 min |
| CPU hotspot | Pyroscope (layer 2) | none: investigation tool | — | — |
| AWS-side failure (ALB 5xx, NAT) | CloudWatch | ❌ not wired | — | gap |
| The whole monitoring stack down | external heartbeat | ❌ no dead-man's switch | — | gap |

Every rule has a runbook in [runbooks/](runbooks/), linked from the alert.

## 4. Maturity level

This is my own five-level scale, not an industry standard.

| Level | Meaning | Lab |
|---|---|---|
| 1. Monitoring | Metrics, dashboards, threshold alerts | ✅ |
| 2. Observability | Metrics, logs and traces linked (exemplar → trace → logs) | ✅ |
| 3. SLO-driven operations | Burn-rate paging, page vs ticket, runbooks, meta-monitoring | ✅ |
| 4. Platform-grade | Label contract, multi-tenancy, profiling, hardened agents, everything from Git, release alerts | ✅ |
| 5. Organisation scale | Many clusters into one hub, SSO + RBAC, paging tool with escalation, tail sampling, chargeback, AWS signals, external heartbeat | 🟡 designed, not built (needs accounts, a domain, a paging tool) |

## 5. Not built, and why

Scale or account limits, each with the production answer in [lab-vs-prod.md](lab-vs-prod.md): distributed mode with RF 3,
hub-and-spoke across accounts and regions, tenant enforced by a gateway, SSO, PagerDuty/Opsgenie, external heartbeat,
tail sampling, CloudWatch signals, span-level profiles (SDK).
