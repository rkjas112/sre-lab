# Argo CD app Degraded

**Severity:** page · **Alert uid:** `argocd-app-degraded` · **Owner:** SRE

## What it means
Argo CD reports an application `Degraded` (a resource it manages is unhealthy: a Deployment not available, a
StatefulSet not ready, a Job failed) or `Missing` (a resource in Git doesn't exist in the cluster) for 10 minutes.

## First checks
1. `argocd app get <name> --core` (or the UI): which resource is unhealthy, and its message.
2. Follow that resource: `kubectl describe` it, then its pods' events and logs (Loki: `{namespace="<ns>"}`).
3. Was there a recent commit? `git log -3 -- gitops/` shows what changed.

## Mitigate
- Revert the last commit for that app; Argo CD syncs the previous version.

## Escalate / communicate
Degraded LGTM apps (loki, tempo, mimir, grafana) mean reduced visibility: say so in the incident channel.
