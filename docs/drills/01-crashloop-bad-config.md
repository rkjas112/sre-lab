# 01. Products missing: a service in CrashLoopBackOff

**Mode:** guided · **Area:** Kubernetes troubleshooting · **Date:** 2026-11-21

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
| 6. Root cause | _in progress_ | | |
| 7. Fix | _in progress_ | | |
| 8. Verify | _in progress_ | | |

### Reading the describe output (step 4 → 5)

```text
Init container   Completed, Exit Code 0         → DB reachable              ✗ not the database
Image            pulled in 548 ms               → image and ECR fine        ✗ not the image
Last State       Error, Exit Code 2             → the app crashed itself    ✗ not OOM (that would be 137)
Started/Finished 17:52:53 → 17:52:53            → dies in the same second   ⚠ startup failure
Events           Back-off restarting failed container
```

Conclusion: a fine image and a reachable DB, yet it dies instantly every time, so the problem is **configuration read at startup**. Next: inspect `Environment:`.

## Commands used

```bash
kubectl get pods -A                                         # every pod, every namespace
kubectl get pods -n otel-demo                               # one namespace
kubectl logs <pod> -n otel-demo --previous                  # logs of the crashed container
kubectl describe pod <pod> -n otel-demo                     # Kubernetes' view: state, config, events
kubectl describe pod <pod> -n otel-demo | sed -n '/Environment:/,/Mounts:/p'   # only the env vars
```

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
