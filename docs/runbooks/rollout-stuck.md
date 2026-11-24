# Deployment rollout stuck

**Severity:** page · **Alert uid:** `rollout-stuck` · **Owner:** SRE

## What it means
A Deployment has had more pods than desired for 10 minutes: the new ReplicaSet never became Ready, so the rollout is frozen half-way.

## First checks
1. `kubectl -n <ns> rollout status deploy/<name>` and `describe` the new pods: readiness probe failing, Pending (no capacity, PVC), crash.

## Mitigate
- Roll back in Git (Argo CD) or `kubectl rollout undo` in an emergency, then fix forward.

## Escalate / communicate
Pending pods with no new node: see Karpenter logs (NodePool limit, quota).
