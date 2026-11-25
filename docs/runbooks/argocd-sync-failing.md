# Argo CD app not syncing

**Severity:** ticket · **Alert uid:** `argocd-sync-failing` · **Owner:** SRE

## What it means
An application has been `OutOfSync` for 15 minutes even though auto-sync is on: the release in Git is not reaching
the cluster. Nothing is broken for users (the old version keeps running), but deploys are blocked. This is the
alert for releases that fail **before any pod exists**, so no pod alert can fire.

## First checks
1. `argocd app get <name> --core`: the sync operation's message. Typical causes:
   - a manifest the API server rejects (schema error, immutable field changed);
   - the admission policy denying a pod (unpinned image, registry not allowed, no memory limit);
   - the AppProject denying a kind or namespace (e.g. a CRD in the observability project);
   - a Helm render error or an unreachable chart repository.
2. `kubectl get events -A --field-selector reason=FailedCreate` for pods the ReplicaSet couldn't create.

## Mitigate
- Fix the manifest in Git, or revert the commit. Never sync by hand around the policy that rejected it.

## Escalate / communicate
If a security fix is the change that can't sync, raise it to a page.
