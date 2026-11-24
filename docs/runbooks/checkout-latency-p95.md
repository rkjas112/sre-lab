# Checkout p95 latency above 1s

**Severity:** ticket · **Alert uid:** `checkout-latency-p95` · **Owner:** SRE

## What it means
Slow checkouts: users still succeed, so this is a ticket, not a page.

## First checks
1. Tempo: search `{ resource.service.name = "checkout" && duration > 1s }` and compare slow traces to fast ones: which child span grew?
2. Mimir: CPU throttling (`container_cpu_cfs_throttled_periods_total`) and memory of checkout and its dependencies.

## Mitigate
- Scale out (HPA limits), fix the slow dependency, raise CPU limits if throttled.

## Escalate / communicate
If p95 passes 3s or errors rise, the SLO burn alerts will page.
