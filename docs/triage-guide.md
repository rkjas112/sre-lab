# Pod triage guide

How we debug a broken service, and how to read Kubernetes' long outputs without getting lost.

## 1. The flow

```text
 ┌──────────────────────┐
 │ 1. REPRODUCE         │  Open the app. Which part is broken? (home page OK, products empty)
 └──────────┬───────────┘
            ▼
 ┌──────────────────────┐
 │ 2. LOCATE            │  kubectl get pods -A          → which namespace, which pod isn't Running
 └──────────┬───────────┘  kubectl get pods -n <ns>
            ▼
 ┌──────────────────────┐
 │ 3. LOGS              │  kubectl logs <pod> -n <ns> --previous   → what the app said before dying
 └──────────┬───────────┘
            │ empty / "unable to retrieve"?
            ▼
 ┌──────────────────────┐
 │ 4. DESCRIBE          │  kubectl describe pod <pod> -n <ns>      → what Kubernetes saw
 └──────────┬───────────┘  read: Last State → Environment → Events
            ▼
 ┌──────────────────────┐
 │ 5. HYPOTHESIS        │  "dies in the same second, exit 2, image + DB fine → bad startup config"
 └──────────┬───────────┘
            ▼
 ┌──────────────────────┐
 │ 6. WHAT CHANGED?     │  Argo CD history / git log -- gitops/   → who changed what, when
 └──────────┬───────────┘
            ▼
 ┌──────────────────────┐
 │ 7. FIX IN GIT        │  revert or fix the commit → Argo CD syncs (no kubectl edit: Argo would undo it)
 └──────────┬───────────┘
            ▼
 ┌──────────────────────┐
 │ 8. VERIFY + PREVENT  │  pod Running, products visible; add a guard so it can't happen again
 └──────────────────────┘
```

## 2. `kubectl get pods`: read the columns

```text
NAME                              READY   STATUS             RESTARTS   AGE
product-catalog-f9d899697-zqqms   0/1     CrashLoopBackOff   5          5m
                                  ▲       ▲                  ▲          ▲
                                  │       │                  │          └ young pod + restarts = broken since deploy
                                  │       │                  └ climbing = keeps dying
                                  │       └ what state it's stuck in (table below)
                                  └ containers ready / total
```

| STATUS | Means | Next command |
|---|---|---|
| `Pending` | Not scheduled on a node | `describe` → Events (resources, taints, PVC) |
| `ContainerCreating` | Scheduled, can't start (volume, network, secret) | `describe` → Events |
| `ImagePullBackOff` / `ErrImagePull` | Can't pull the image | `describe` → Events (tag, registry auth, arch) |
| `CrashLoopBackOff` / `Error` | Starts, then dies | `logs --previous`, then `describe` → Last State |
| `OOMKilled` | Went over its memory limit | `describe` → Limits; Grafana memory graph |
| `Running` but `0/1` | Running, readiness probe failing | `describe` → Events (probe failures); `logs` |
| `CreateContainerConfigError` | Missing ConfigMap / Secret / key | `describe` → Events |

## 3. `kubectl describe pod`: a map of the wall of text

Don't read it top to bottom. Jump to these sections in this order:

```text
Name / Namespace / Node ............. skim: which node, which zone
Labels / Annotations ................ skip (unless debugging selectors)
Init Containers ..................... ② did setup steps succeed? (Exit Code 0 = yes)
Containers:
  Image ............................. ④ right image/tag/digest?
  State / Last State ................ ① HOW IT DIED: Reason + Exit Code + Started/Finished
  Restart Count ..................... how many times
  Limits / Requests ................. ⑤ memory too low? (OOM)
  Environment ....................... ③ THE CONFIG IT WAS GIVEN: look for typos, wrong hosts/ports
  Mounts ............................ files/secrets it expects
Conditions .......................... skip (summary of Ready/Scheduled)
Volumes ............................. which ConfigMaps/Secrets/PVCs
Events (bottom!) .................... ① WHAT KUBERNETES DID, in time order: read this FIRST
```

**Rule of thumb:** read **Events** (bottom) first, then **Last State**, then **Environment**.

### Exit codes

| Code | Meaning | Usual cause |
|---|---|---|
| 0 | Exited cleanly | A process that shouldn't exit did (wrong command) |
| 1 | App error | Exception, bad config, can't connect |
| 2 | Go `panic` / shell misuse | Invalid value parsed at startup |
| 126 / 127 | Not executable / command not found | Wrong entrypoint, wrong-arch image |
| 137 | Killed (SIGKILL) | OOMKilled, or failed liveness probe |
| 143 | SIGTERM | Graceful stop (normal during deploys) |

### Timing tells you a lot

| Started → Finished | Suggests |
|---|---|
| Same second | Startup failure: config, missing file, bad flag |
| Seconds to a minute | Can't reach a dependency (DB, DNS), or a liveness probe kills it |
| Hours | Memory leak (OOM), or slow resource exhaustion |

## 4. Cutting huge output down

```bash
# Only the Events section
kubectl describe pod <pod> -n <ns> | sed -n '/^Events:/,$p'

# Only how it died
kubectl describe pod <pod> -n <ns> | grep -A6 'Last State'

# Only the env vars
kubectl describe pod <pod> -n <ns> | sed -n '/Environment:/,/Mounts:/p'

# Exact fields, no noise
kubectl get pod <pod> -n <ns> -o jsonpath='{.status.containerStatuses[0].lastState}'

# Recent events across the namespace, newest last
kubectl get events -n <ns> --sort-by=.lastTimestamp | tail -20

# Logs: last 50 lines, one container, recent only
kubectl logs <pod> -n <ns> -c <container> --tail=50 --since=10m
```

### When logs are empty
1. `--previous`: the crashed attempt, not the current one.
2. `describe` → Last State / Events: Kubernetes' view exists even if the app said nothing.
3. Grafana → Loki: logs shipped off the node survive restarts and deleted pods. (In this lab, some services log through OTel to Loki rather than stdout.)

## 5. Fix through Git, not kubectl

```text
kubectl edit deploy ...      ──▶  Argo CD self-heal reverts it within minutes  ✗
git revert <bad commit>      ──▶  push ──▶ Argo CD syncs ──▶ audit trail          ✓
```
