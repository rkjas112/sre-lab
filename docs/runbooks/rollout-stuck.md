# Deployment rollout stuck

**Severity:** page · **Alert uid:** `rollout-stuck` · **Owner:** SRE

## What it means
The Deployment's `Progressing` condition turned False (`ProgressDeadlineExceeded`): for `progressDeadlineSeconds`
(default 10 minutes) the new ReplicaSet made no progress. The old pods keep serving, so users may not notice yet,
but the release is frozen half-way and the next failure has no healthy spare.

## First checks
1. `kubectl -n <ns> rollout status deploy/<name>` and `kubectl -n <ns> describe deploy/<name>` (Conditions).
2. `describe` a new pod: readiness probe failing, Pending (see `pods-pending`), CrashLoopBackOff (see `container-waiting`).
3. Grafana: the Service overview dashboard for the service: did errors or p99 move when the new pods started?

## Mitigate
- Roll back through Git: revert the commit, Argo CD syncs the old version. `kubectl rollout undo` only in an
  emergency (Argo CD self-heal will put the Git version back, so revert Git too).

## Escalate / communicate
If the SLO alerts also fire, it's an incident: roll back first, debug after.
