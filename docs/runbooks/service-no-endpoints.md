# Service has no ready endpoints

**What it means:** a Service has no Ready pod behind it. Every new connection to its name fails, even if the pods
themselves look healthy. Existing connections (connection pools) may keep working for a while, so errors can be
partial and confusing.

**First checks**
1. Which Service: the alert's `endpointslice` label minus the random suffix (`astronomy-db-9b4c7` → `astronomy-db`).
2. `kubectl -n <ns> describe svc <name>`: compare `Selector` with the pod labels
   (`kubectl -n <ns> get pods --show-labels`). A label that no pod has = empty Service.
3. `kubectl -n <ns> get endpointslices -l kubernetes.io/service-name=<name>`: `<unset>` endpoints confirms it.
4. Pods exist but not Ready? Then it's a readiness problem, not a selector problem: see `container-waiting`.
5. `git log -- <path of the Service manifest>`: what changed.

**Fix:** revert the change in Git. If Argo CD doesn't apply the revert, check for a sync stuck on a hook
(`kubectl -n argocd get application <app> -o jsonpath='{.status.operationState.message}'`); if it says
"waiting for completion of hook", run `argocd app terminate-op <app> --core` so the next sync can start.

**Seen in:** drill S3 (2026-11-25), a selector change on `astronomy-db`.
