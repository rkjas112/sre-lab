# 03. Tracing down: Tempo OOMKilled while completing a block

**Mode:** guided (real incident, not injected) · **Area:** Kubernetes memory, StatefulSets, observability · **Date:** 2026-11-21 · **Customer impact:** none (engineers lost traces)

## The problem (as reported)

> [page] Container stuck waiting (CrashLoop, config, image). namespace `observability`, pod `tempo-0`, container `tempo`. Firing since 20:33.

Caught by the new `container-waiting` alert within minutes of it going live. Nobody had noticed it before.

![alert email](img/03-alert-email.webp)

## Impact first, then commands

| Question | Answer |
|---|---|
| Customers hurt? | No. Tempo only stores traces; the shop doesn't depend on it |
| Who is hurt? | Engineers: no traces while it's down, so the next incident is harder to debug |
| Still working? | SLO alerts: they use span metrics from the collector, not Tempo |
| Data lost? | Traces sent while it's down: the collector retries, then drops them |
| Right severity? | `ticket`, not `page` (no customer impact). Fix in G3 |

## Approach

| Step | Command | What I learned |
|---|---|---|
| 1. Status | `kubectl -n observability get pod tempo-0` | `0/1 CrashLoopBackOff`, 43 restarts: starts and dies. `-0` suffix = StatefulSet (fixed name + own disk) |
| 2. Events | `describe pod tempo-0` → Events | Image already present (not an image issue); `BackOff` x220. Events say *that* it dies, not *why* |
| 3. Last State | `describe pod tempo-0 \| grep -A5 "Last State"` | `OOMKilled`, exit 137, lived **7 seconds** |
| 4. Limit | `describe pod tempo-0 \| grep -A4 Limits` | memory limit 1536Mi, request 512Mi |
| 5. Logs | `logs tempo-0 --previous`, trimmed to time + level + msg | Every run: WAL replay OK → "Tempo started" → "completing block" → killed 9 s later |
| 6. Node | `describe node <node> \| grep -A8 "Allocated resources"` | Node memory requests 98%, limits **172%**: overcommitted |

### Reading the clues

```text
OOMKilled + exit 137   kernel killed it for going over its memory limit (137 = 128 + SIGKILL 9)
dies after 7 s         not a slow leak: it needs a lot of memory right at startup
"completing block"     last words: packing hours of traces into one block, in memory
same every restart     the block is still on disk (WAL), so it tries again and dies again
```

### Root cause (plain words)

Tempo writes incoming traces to a notebook on disk (the WAL), then packs them into a box (a block) for S3. Packing loads the whole block into memory. After hours of shop traffic the block was too big to pack within 1.5 GiB, so the kernel killed it. On restart the same block was waiting, so it died again: a loop.

## Fix

1. `gitops/observability/values/tempo.yaml`: memory request 512Mi → 2Gi, limit 1536Mi → 3Gi (the request too, because the node was overcommitted); `ingester.max_block_bytes` 100 MB and `max_block_duration` 5m so blocks stay small. Rendered with `helm template` first.
2. Commit + push; Argo CD updated the StatefulSet.
3. `kubectl delete pod tempo-0` once (a StatefulSet won't replace a pod that never gets Ready).
4. The 2Gi request didn't fit on any existing node, so **Karpenter added a node in about 80 s**; the pod followed its disk to the same AZ.

**Verified:**
```text
completing block → block completed (4 s) → flushing block     tempo-0 1/1 Running, 0 restarts
```
One partial block from the crashed runs was unreadable and removed ("failed to replay block. removing."): a few minutes of traces lost, as expected.

## Production version

| Lab | Production |
|---|---|
| One Tempo pod | Distributed Tempo: 3+ ingesters across AZs, replication factor 3 |
| Guessed limit | Sized from memory graphs / VPA recommendation |
| Request ≠ limit | Memory request = limit for stateful pods (Guaranteed QoS) |
| Every trace kept | Tail sampling in the collector: ~10% normal, 100% errors and slow |
| No ingest limits | Per-tenant ingestion rate limits |
| Shared nodes | Dedicated node pool for observability |
| No self-alerts | Alert at 80% of memory limit; "no traces arriving" alert |

## Things learned along the way

- **Exit codes:** 137 = 128 + 9 (SIGKILL: OOM, or ignored SIGTERM past the grace period). 143 = 128 + 15 (SIGTERM: normal shutdown). 1 = the app crashed itself.
- **Where the cause lives in `describe`:** CrashLoopBackOff → `Last State` (Reason, Exit Code). CreateContainerConfigError → `Events` (it never ran, so no Last State).
- **Reading logfmt logs:** read the last lines first, then warn/error; per line read only time, level, msg.
  ```bash
  kubectl logs <pod> --previous | tail -12 | sed -E 's/.*level=([a-z]+) ts=[^T]+T([0-9:]+)[^ ]* caller=[^ ]+ msg=("[^"]*"|[^ ]+).*/\2  \1  \3/'
  ```
- **OOMKill has two suspects:** the container's limit and the node's memory. Check both.
- **Alert noise seen in the inbox:** the same alert re-sent every ~5 minutes, and a Node not Ready page for what looks like normal Karpenter scale-down. Both go to G3.

## Cross-questions (Claude-written practice questions)

**Q: Why did it die after 7 seconds and not after hours?**
A leak grows slowly. Dying at the same step seconds after every start means startup work itself needs more memory than the limit: here, completing a large block.

**Q: Requests vs limits?**
Request = what the scheduler reserves (placement). Limit = the ceiling the kernel enforces (OOMKill for memory, throttling for CPU). A node can be overcommitted on limits; if pods actually use them, the node runs out and the kernel starts killing.

**Q: Why not just raise the limit?**
On an overcommitted node, a higher limit isn't real memory. Raise the request so the scheduler places the pod where the memory exists.

**Q: Could you just delete the WAL?**
Yes, it recovers fast, but you lose traces not yet shipped to S3. Fine as a last resort; say the trade-off out loud.

**Q: Why didn't the StatefulSet roll out the fix on its own?**
With the default `OrderedReady` policy, a StatefulSet waits for the current pod to be Ready before replacing it. A crashlooping pod never is, so you delete it once by hand (see build story 11).
