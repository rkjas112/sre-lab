# Error budget burning fast (14.4x)

**Severity:** page · **Alert uid:** `slo-fast-burn` · **Owner:** SRE

## What it means
A service fails more than 7.2% of server requests over both the last hour and the last 5 minutes. At this rate the whole 30-day error budget (0.5%) is gone in about 2 days.

## First checks
1. Grafana > Explore > Mimir: run the SLO query from the rule; the `service_name` label names the service.
2. Click an exemplar on the error-rate panel > the trace in Tempo: which span is red, and what is its status message?
3. From the span, 'Logs for this span' > Loki: the error text for that trace ID.
4. What changed? Argo CD > the app's history (a deploy in the last hour?), feature flags (flagd), node events.

## Mitigate
- A bad release: roll back in Git (`git revert` of the deploy commit); Argo CD syncs it.
- A dependency failing (payment, Kafka, Postgres): fail over or degrade; check that dependency's runbook.
- A feature flag: turn it off in flagd.

## Escalate / communicate
Post in the incident channel within 15 minutes (impact, what we know, next update time). Escalate to the service owner if not mitigated in 30 minutes.
