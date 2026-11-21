# 01. Products missing: a service in CrashLoopBackOff

**Mode:** guided · **Area:** Kubernetes troubleshooting · **Date:** 2026-11-21 · **Time to fix:** ~25 min

## The problem (as reported)

> [P2] Customers report: the home page loads, but there are no products. `/api/products` returns 500. Started a few minutes ago.

![Hot Products section is empty](img/01-empty-products.webp)

## Approach

```text
Reproduce ─▶ Locate the pod ─▶ Logs ─▶ Describe ─▶ Hypothesis ─▶ What changed? ─▶ Fix in Git ─▶ Verify
```

| Step | What we did | Why | What we learned |
|---|---|---|---|
| 1. Reproduce | Opened the shop, scrolled to Hot Products | Confirm the symptom yourself; narrow the scope | The page shell renders (edge and frontend OK); the product list is empty, so something behind the frontend is failing |
| 2. Locate | `kubectl get pods -A` | One view of every pod in every namespace | Only `product-catalog` is unhealthy: `0/1 Error`, 4 restarts, 2 minutes old |
| 3. Logs | `kubectl logs <pod> -n otel-demo --previous` | `--previous` shows the run that crashed, not the fresh restart | `unable to retrieve container logs`: the old container's log was already cleaned up. Logs aren't always there |
| 4. Describe | `kubectl describe pod <pod> -n otel-demo` | Kubernetes' own record exists even when the app logged nothing | See below |
| 5. Hypothesis | Read Last State, Init Containers, Image, Events | Rule things out one by one | Bad startup config (see below) |
| 5b. Find the value | `kubectl describe pod … \| sed -n '/Environment:/,/Mounts:/p'` | Cut 150 lines down to the config only | `PRODUCT_CATALOG_PORT: 8O88`: letter **O**, not zero. Compared with `FLAGD_PORT: 8013` |
| 6. What changed? | `git log --oneline -5 -- gitops/shop/`, then `git show 6e2fb11` | GitOps: every change is a commit. Find the change, not just the value | Commit `6e2fb11` "shop: values cleanup" (17:42) added the line; incident started right after |
| 7. Fix | `git revert --no-edit 6e2fb11` + `git push` | Revert is fast, safe on a shared branch, keeps the audit trail. Argo CD syncs it | New commit `c5612be` undoes the bad one |
| 8. Verify | Reload the shop; `kubectl get pods -n otel-demo` | Confirm from the user's side and the cluster's side | Products back; pod `1/1 Running`, 0 restarts; Argo CD `Synced/Healthy` |

### Reading the describe output (step 4 → 5)

```text
Init container   Completed, Exit Code 0         → DB reachable              ✗ not the database
Image            pulled in 548 ms               → image and ECR fine        ✗ not the image
Last State       Error, Exit Code 2             → the app crashed itself    ✗ not OOM (that would be 137)
Started/Finished 17:52:53 → 17:52:53            → dies in the same second   ⚠ startup failure
Events           Back-off restarting failed container
```

Conclusion: a fine image and a reachable DB, yet it dies instantly every time, so the problem is **configuration read at startup**. Next: inspect `Environment:`.

### Root cause

```text
Commit 6e2fb11 ("shop: values cleanup") set PRODUCT_CATALOG_PORT="8O88" (letter O)
  → Argo CD synced it → app read the port at startup → invalid port → Go panic, exit 2
  → kubelet restarted it → same crash → CrashLoopBackOff → /api/products 500, empty product list
```

![Products restored](img/01-products-restored.webp)

### Prevention

| Guard | How it stops this |
|---|---|
| CI renders and validates manifests (`helm template` + schema / policy check, e.g. a port must be numeric) | Bad value fails in the PR, never reaches the cluster |
| PR review on `gitops/` with required approval | A second person reads the diff |
| Readiness probe + rolling update with `maxUnavailable: 0` and 2+ replicas | The old pods keep serving while the new one crashes; users see nothing |
| Alert on CrashLoopBackOff / restarts (we have "Container restarting repeatedly") | You hear about it before customers do |
| Meaningful commit messages | "values cleanup" hid a behaviour change |

### STAR (2 minutes)

- **Situation:** customers reported the shop's home page loaded but no products showed; the products API returned 500.
- **Task:** restore the product list and find what caused it.
- **Action:** reproduced it in the browser, which showed the frontend was fine and something behind it failed. `kubectl get pods -A` showed product-catalog in CrashLoopBackOff. Logs from the crashed container were already gone, so I used `describe`: exit code 2, dying in the same second, image pulled and DB reachable, which pointed to startup config. The env vars showed the port set to `8O88` with a letter O. Because we run GitOps, I traced it to the commit that added it, reverted it with `git revert`, and Argo CD rolled it out.
- **Result:** products back within about 25 minutes, no kubectl changes, full audit trail. Follow-ups: manifest validation in CI, two replicas with a readiness probe so a bad rollout doesn't take the service down, and a restart alert.

## Commands used

```bash
kubectl get pods -A                                         # every pod, every namespace
kubectl get pods -n otel-demo                               # one namespace
kubectl logs <pod> -n otel-demo --previous                  # logs of the crashed container
kubectl describe pod <pod> -n otel-demo                     # Kubernetes' view: state, config, events
kubectl describe pod <pod> -n otel-demo | sed -n '/Environment:/,/Mounts:/p'   # only the env vars
git log --oneline -5 -- gitops/shop/                        # recent changes to the shop's config only
git log -3 --format='%h %ad %an %s' --date=relative -- gitops/shop/   # with time and author
git show <commit>                                           # the diff of one commit
git revert --no-edit <commit> && git push                   # undo it safely
```

Gotcha: `sed` (or `grep`) run alone waits for input on stdin and looks "hung". It needs text piped in with `|`. Press Ctrl+C to get out.

## Cross-questions

**Q: Why `--previous`?**
In CrashLoopBackOff the current container may have just started and logged nothing. `--previous` shows the run that crashed.

**Q: The logs are empty. Now what?**
`describe` (Last State, Events), then `kubectl get events`, then the central log store (Loki or CloudWatch), which keeps logs after the pod or container is gone.

**Q: What's CrashLoopBackOff, exactly?**
The container keeps exiting, and the kubelet waits longer before each restart (10s, 20s, 40s … capped at 5 minutes). It's a symptom, not a cause.

**Q: Exit code 1 vs 2 vs 137 vs 143?**
1: app error. 2: Go panic or shell misuse. 137: SIGKILL, usually OOMKilled. 143: SIGTERM, a normal graceful stop.

**Q: Why is the init container's success useful?**
It ran `nc -z astronomy-db 5432` and succeeded, which proves DNS and network to the database work. That removes a whole branch of suspects.

**Q: kubectl vs eksctl?**
eksctl (or Terraform) manages the cluster in AWS; kubectl manages workloads inside it through the Kubernetes API. We use Terraform for the cluster, so eksctl isn't used.

**Q: How do you find the right namespace when you don't know the app?**
`kubectl get pods -A | grep <name>`. In practice, the alert's labels, Argo CD's destination, or team naming conventions tell you.

**Q: Only one pod was red here. What if ten were?**
Find the earliest failure (age, restart counts, event times). Dependencies fail first; everything that calls them shows symptoms after.

**Q: How did you know it was config and not code?**
The image hadn't changed (same digest as before) and it died in under a second. A code change would show a new image; a dependency issue would take seconds (timeouts).

**Q: Why not `kubectl edit` to fix it fast?**
Argo CD self-heal would put the bad value back from Git, and Git would still hold the bug. Fix the source of truth.

**Q: `git revert` vs `git reset`?**
Revert adds a new commit that undoes any chosen commit; history is kept and a normal push works. Reset rewrites history and needs a force-push, which breaks everyone else on a shared branch.

**Q: Could users have been protected even with the bad commit?**
Yes, but not by `maxUnavailable: 0` alone; we already had that. See "Why customers were hit" below: the missing piece was a readiness probe (+ `minReadySeconds`).

**Q: How would you find this faster next time?**
An alert on restarts points at the pod immediately; Argo CD's history shows which sync changed it; the diff shows the line.

## Why customers were hit (solved afterwards)

Drill 02 used the same rollout settings (`maxUnavailable: 0`, `maxSurge: 1`) and had no outage. Why did this one?

Found in the **EKS audit log** (CloudWatch Logs Insights on `/aws/eks/sre-lab/cluster`, filtered to `product-catalog` writes) plus kube-state-metrics history in Mimir:

```text
17:42:59  Argo CD patches the Deployment → deployment-controller creates ReplicaSet f9d899697
17:43:00  scheduler binds the new pod
17:43:04  new container starts → NO readiness probe → counted Ready at once → added to Service endpoints
17:43:05  Deployment sees 1 new pod available → scales the old ReplicaSet to 0 → old pod killed
17:43:0x  new container panics on port "8O88" → CrashLoopBackOff → zero working pods → 500s
```

**Root cause of the impact:** product-catalog has no readiness probe and no `minReadySeconds`, so "the container started" counted as "healthy" for the one second it took to replace the good pod. In drill 02 the container never started, so it was never Ready and the old pod stayed.

**Fix:** a readiness probe (gRPC health check on the service port) plus `minReadySeconds: 10`, so a pod must stay Ready for 10 s before it counts as available.

```bash
# The audit-log query used (Logs Insights)
fields @timestamp, verb, objectRef.resource, objectRef.name, user.username
| filter objectRef.namespace = "otel-demo" and objectRef.name like /product-catalog/
    and verb in ["create","update","patch","delete"]
| sort @timestamp asc
```

**Q: You had maxUnavailable 0. Why was there still an outage?**
Because "available" is only as good as the readiness signal. Without a probe, a pod is Ready the moment its container starts; this one crashed a second later, after the Deployment had already removed the old pod. Readiness probe + `minReadySeconds` close that gap.

**Q: How did you prove the sequence?**
EKS control-plane audit logs in CloudWatch: they record every API write with the caller (Argo CD, deployment-controller, scheduler, kubelet), to the millisecond.
