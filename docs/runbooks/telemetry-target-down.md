# Observability component down

**Severity:** page · **Alert uid:** `telemetry-target-down` · **Owner:** SRE

## What it means
Loki, Tempo, Mimir, Grafana, Alloy or kube-state-metrics stopped answering scrapes. We are partially blind: other alerts may be silent.

## First checks
1. `kubectl -n observability get pods` and `-n telemetry-agents`; `describe` the failing one (OOMKilled? PVC? S3 AccessDenied in logs?).

## Mitigate
- Restart it; raise memory if OOMKilled; check its Pod Identity association and S3 bucket policy.

## Escalate / communicate
Treat as an incident: an unmonitored production system is at risk.
