# No traces arriving

**Severity:** page · **Alert uid:** `telemetry-no-spans` · **Owner:** SRE

## What it means
Span metrics have dropped to zero: either the shop is down or the trace pipeline (apps > collector > Tempo > metrics generator > Mimir) is broken.

## First checks
1. Is the shop up (CloudFront URL)? If yes, the pipeline: collector pods in telemetry-agents, Tempo logs, Mimir ingestion.
2. NetworkPolicy change? Tenant header missing (401 'no org id' in Tempo/Mimir logs)?

## Mitigate
- Fix the broken hop; collectors buffer briefly, so act fast.

## Escalate / communicate
If the shop itself is down, this is the user-facing incident.
