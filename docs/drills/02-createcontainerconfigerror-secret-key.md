# 02. Deploy stuck: CreateContainerConfigError (missing Secret key)

**Mode:** solo (variant of drill 01) · **Area:** Kubernetes, secrets, rolling updates · **Date:** 2026-11-21 · **Customer impact:** none

## The problem (as reported)

> [P3] Deploy stuck. The latest shop change was merged 10 minutes ago, but Argo CD still shows the `shop` app as Progressing, not Healthy. Customers haven't complained yet.

![shop app Degraded but Synced](img/02-argocd-degraded.png)

## Approach

| Step | What I did | Why | What I learned |
|---|---|---|---|
| 1. Reproduce | Opened Argo CD (`port-forward svc/argocd-server 8080:80`) | The symptom lives in Argo CD, not the shop | `shop` is **Degraded + Synced**: the cluster matches Git, but what Git deployed is unhealthy |
| 2. Locate | Opened the app's resource tree | Argo CD points at the culprit | "Caused by Deployment accounting". Two ReplicaSets: rev 2 Degraded, rev 1 Healthy |
| 3. Logs | Logs tab on the broken pod | First instinct | No logs: `waiting to start: CreateContainerConfigError`. The container never started, so there's nothing to log |
| 4. Describe | `kubectl describe pod <pod> -n otel-demo` → Events | Kubernetes says why it couldn't build the container | `couldn't find key accounting-dsn in Secret otel-demo/astronomy-db-credentials` (x117 over 27 min) |
| 5. Check the Secret | `kubectl describe secret astronomy-db-credentials -n otel-demo` | Shows key names and sizes, never the values | Secret has `accounting_dsn` (underscore); the pod asked for `accounting-dsn` (hyphen) |
| 6. What changed? | `git log --oneline -5 -- gitops/shop/`, `git show 8b724ea` | Find the change, not just the value | "shop: align secret key naming" changed the reference `_` → `-` |
| 7. Fix | `git revert --no-edit 8b724ea` + `git push` | Fix at the source of truth that changed (Git), not the Secret | Commit `135b3b2` |
| 8. Verify | Argo CD tree; `kubectl get rs` | Confirm the rollout finished | Healthy/Synced. The old ReplicaSet was reused as rev 3; the bad one scaled to 0 |

![resource tree: two ReplicaSets](img/02-argocd-tree.webp)
![logs tab: CreateContainerConfigError](img/02-argocd-logs.webp)

### Root cause

```text
Commit 8b724ea changed secretKeyRef key accounting_dsn → accounting-dsn
  → new pod template → new ReplicaSet (rev 2) → kubelet can't find the key → container never created
  → CreateContainerConfigError → rollout stalls → Argo CD Progressing → Degraded (progress deadline passed)
  → old pod (rev 1) keeps serving → no customer impact
```

### Why customers weren't affected

```text
Deployment accounting, replicas 1, RollingUpdate
  maxUnavailable 25% of 1 → rounds DOWN to 0  → never remove the working pod first
  maxSurge       25% of 1 → rounds UP   to 1  → start the new pod alongside it
New pod never becomes Ready → old pod is never removed → rollout freezes, service keeps running
```

### Why fix the reference, not the Secret

- The Secret is `managed=true` by External Secrets Operator, from AWS Secrets Manager. `kubectl edit secret` would be overwritten at the next refresh (1 minute).
- The Secret didn't change. The pod's reference did.
- The convention is `snake_case` (`catalog_dsn`, `app_user`); the commit broke it.

### Prevention

| Guard | How it stops this |
|---|---|
| CI renders the chart and checks every `secretKeyRef` key against the ExternalSecret's declared keys | Fails the PR |
| Alert on Argo CD app health ≠ Healthy for 10+ min, or on `kube_deployment_status_replicas_unavailable` | You hear about it before the next deploy piles on |
| Rolling update with `maxUnavailable: 0` (default rounds to this at 1 replica) | A bad release stalls instead of causing an outage |
| Meaningful commit messages + PR review | "align naming" hid a breaking rename |

### STAR (2 minutes)

- **Situation:** after a merge, Argo CD showed the shop app stuck Progressing and then Degraded, though customers weren't complaining.
- **Task:** find why the rollout was stuck and fix it before it turned into an outage.
- **Action:** Argo CD's resource tree pointed at the accounting Deployment, with two ReplicaSets: the new one failing, the old one healthy. The new pod had no logs because it never started (CreateContainerConfigError). `describe` showed the pod asked for a Secret key `accounting-dsn` that didn't exist; `describe secret` showed the real key was `accounting_dsn`. I traced it to the commit that renamed the reference and reverted it. I didn't touch the Secret, because External Secrets manages it and would overwrite any manual edit.
- **Result:** the rollout completed; the original pod served throughout, so zero customer impact. Follow-ups: a CI check that secret key references exist, and an alert on stuck rollouts.

## Commands used

```bash
kubectl -n argocd port-forward svc/argocd-server 8080:80                    # Argo CD UI on localhost:8080
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl describe pod <pod> -n otel-demo                                     # Events: why it couldn't start
kubectl describe secret <name> -n otel-demo                                 # key names + sizes, no values
kubectl get rs -n otel-demo -l app.kubernetes.io/component=accounting       # ReplicaSets = versions
git log --oneline -5 -- gitops/shop/ && git show <commit>
git revert --no-edit <commit> && git push
```

## Cross-questions

**Q: CrashLoopBackOff vs CreateContainerConfigError?**
CrashLoopBackOff: the container started and keeps dying, so it's the app's problem and there are logs. CreateContainerConfigError: Kubernetes couldn't build the container (missing ConfigMap, Secret or key), so it never started and there are no logs. Go straight to `describe` → Events.

**Q: Argo CD says Synced but Degraded. What does that mean?**
Synced: the cluster matches Git. Degraded: what's running is unhealthy. Argo CD did its job; the problem is in what Git asked for.

**Q: Why were there two ReplicaSets?**
Each ReplicaSet is one version of the pod template. During a rolling update both exist: the new one scaling up, the old one scaling down. Nothing to do with nodes or AZs.

**Q: Why no outage?**
At 1 replica, `maxUnavailable` 25% rounds down to 0, so Kubernetes never removes the working pod before the new one is Ready. The rollout just stalls.

**Q: After the revert, why didn't a new pod start?**
The revert restored the exact old pod template. Same template hash, so the Deployment reused the old ReplicaSet (renumbered rev 3) and scaled the bad one to 0.

**Q: How do you look at a Secret safely?**
`kubectl describe secret` shows key names and byte sizes only. `-o yaml` or `-o jsonpath='{.data}'` prints base64 values, which is effectively plaintext: don't paste that anywhere.

**Q: Why not `kubectl edit secret` to add the hyphenated key?**
External Secrets owns that Secret and would overwrite the edit within a minute. And it would cement a naming mistake. Fix what changed, at its source of truth.

**Q: What error would an access problem show instead?**
`forbidden` / `AccessDenied` (RBAC or IAM). `secret "X" not found` means the whole Secret is missing. `couldn't find key` means the Secret exists but the key doesn't.

## Compared with drill 01

Same rollout settings, opposite outcome. Here the container never started, so it was never Ready and the old pod stayed. In drill 01 the container started for a second with no readiness probe, counted as Ready, and the old pod was killed. Details in [drill 01](01-crashloop-bad-config.md#why-customers-were-hit-solved-afterwards).
