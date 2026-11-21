# Final revision sheet

Read top to bottom the night before and the morning of. Each card: **trigger → steps → one line to say**. ⭐ = brownie points (the detail that sounds senior).

---

## 0. The opening move (every incident)

```text
SYMPTOM → IMPACT → SEVERITY → then commands
what did we see?   who is hurt?   page now or ticket?
```
⭐ Say impact before touching a terminal: *"First, is the customer affected, and how badly?"*

## 1. Triage ladder (Kubernetes)

```text
1 get pods -A            → which pod, STATUS + RESTARTS
2 describe pod           → CrashLoop? read Last State (Reason, Exit Code)
                           Never started? read Events
3 logs --previous        → the run that died (last lines first)
4 what changed?          → git log -- <path>, git show, Argo CD history
5 fix in Git             → git revert (not reset, not kubectl edit)
6 verify                 → Argo Healthy, get rs, graph back to normal
```
⭐ *"I fix at the source of truth. A `kubectl edit` gets self-healed away by Argo CD."*

## 2. Read the signs fast

| You see | It means | Look at |
|---|---|---|
| CrashLoopBackOff | Started, keeps dying | Last State + `logs --previous` |
| CreateContainerConfigError | Never started (missing ConfigMap/Secret/key) | Events |
| ImagePullBackOff | Can't pull image | Events (name, tag, auth, NAT) |
| Pending | Can't be scheduled | Events (resources, taints, PVC AZ) |
| OOMKilled, exit 137 | Over memory limit, kernel SIGKILL | limit, node memory, timing |

**Exit codes:** `1` app error · `137` = 128+9 SIGKILL (OOM or ignored SIGTERM) · `143` = 128+15 SIGTERM (normal stop) · `127` command not found.
⭐ *"137 is 128 plus signal 9."*

---

## Drill 01: products missing (CrashLoopBackOff)

```text
symptom   Hot Products empty, customers hit
clues     product-catalog CrashLoopBackOff · exit 1/2 · logs: bad port "8O88" (letter O)
cause     bad env value in a commit
fix       git revert → Argo syncs
WHY CUSTOMERS WERE HIT: no readiness probe → new pod "Ready" the instant it started
          → old pod killed → new one panicked → 0 pods
```
**Prevention:** readiness probe + `minReadySeconds`; CI validation of config.
⭐ *"Rolling updates are only as safe as your readiness probe."*
⭐ I proved the timeline from the **EKS audit log in CloudWatch Logs Insights**: new pod Ready at :04, old pod killed at :05.
⭐ The outage is visible in Grafana: error spike from deploy to revert, which gives MTTR on a graph (~37 min, no alert at the time).

## Drill 02: deploy stuck (CreateContainerConfigError)

```text
symptom   Argo CD Degraded + Synced, customers fine
clues     two ReplicaSets (new failing, old healthy) · no logs · Events: couldn't find key accounting-dsn
          · describe secret shows accounting_dsn (underscore)
cause     commit renamed the key reference
fix       git revert the reference (Secret untouched: ESO would overwrite it)
WHY NO IMPACT: 1 replica → maxUnavailable 25% rounds DOWN to 0 → old pod never removed
```
⭐ *"Synced means cluster = Git. Degraded means what Git asked for is unhealthy."*
⭐ `describe secret` shows key names + sizes only; `-o yaml` is base64, effectively plaintext.
⭐ Revert reused the old ReplicaSet (same template hash), renumbered as a new revision.

## Drill 03: tracing down (Tempo OOMKilled), a REAL incident

```text
symptom   alert email: Container stuck waiting, tempo-0 (my new alert caught it)
impact    customers fine · engineers blind on traces · severity should be TICKET not page
clues     CrashLoopBackOff, 43 restarts · Last State OOMKilled 137 · lived 7 s
          · logs: replay OK → "completing block" → killed · node requests 98%, limits 172%
cause     hours of traces in one block; packing it needed > 1.5 GiB
fix       request 512Mi→2Gi, limit 1.5→3Gi, max_block_bytes 100MB, max_block_duration 5m
          → git push → Argo → delete pod once (StatefulSet won't replace a never-Ready pod)
          → Karpenter added a node in ~80 s → "block completed" → Running, 0 restarts
```
⭐ *"An OOMKill has two suspects: the container limit and the node's memory."*
⭐ *"Dies in seconds, every time = startup work, not a leak."*
⭐ *"I raised the request, not just the limit: the node was overcommitted, and Karpenter provisions on requests."*
⭐ Rendered the chart with `helm template` before pushing.
⭐ Production: distributed Tempo (3 ingesters, RF 3, across AZs), tail sampling, memory request = limit (Guaranteed QoS), alert at 80% of limit.

## Story 14: alerts that never reached anyone

```text
found     contact point = placeholder · SLO queries on wrong metric names (NoData) · no waiting-reason rule
fixed     Gmail app password → Secrets Manager (by CLI, never in TF state) → ESO → Grafana SMTP
          · new rules: container waiting, rollout stuck, node not ready
gotcha    crashlooping container is briefly Running → for-timer resets → max_over_time([5m])
proof     first email caught tempo-0 within minutes
```
⭐ *"An alert you haven't seen fire is an assumption."*
⭐ Noise I spotted: same alert re-sent every ~5 min; node-not-ready paged on normal Karpenter scale-down → alert fatigue is a reliability risk.

---

## Concept cards

**Readiness vs liveness**
```text
readiness  fails → removed from Service, NOT restarted   (can I take traffic?)
liveness   fails → container restarted                    (am I stuck for good?)
```
⭐ Never point liveness at the database: all pods restart together, thundering herd. If every pod's readiness depends on one DB, the Service has 0 endpoints anyway, so handle DB failure in the app (timeouts, circuit breaker).

**Requests vs limits**
```text
request → scheduler reserves it (placement, Karpenter sizing)
limit   → kernel enforces it (memory: OOMKill · CPU: throttling)
```
⭐ Overcommit = limits > node memory. Fine until everyone uses it.

**Karpenter**
```text
pod Pending (insufficient request) → Karpenter picks cheapest fitting type from NodePool,
in the volume's AZ → EC2 → node joins (~60–90 s) → scheduler binds
```
⭐ Reacts to **requests**, not limits or real usage.

**Deployment vs StatefulSet**
⭐ `-0` suffix = StatefulSet: stable name + own PVC. OrderedReady: won't replace a pod that never becomes Ready, so delete it once by hand.

**GitOps flow (Helm + Argo CD)**
```text
chart (pinned, Grafana repo) + values (our Git) → Argo CD renders → applies → self-heals drift
```
⭐ I change only the values file; `helm template` locally first; never `helm upgrade` or `kubectl edit` in a GitOps cluster.

**LGTM**
```text
Mimir   metrics   "something is wrong"   (Prometheus-compatible, S3, scales out)
Tempo   traces    "where"
Loki    logs      "why"                  (indexes labels only, cheap)
Grafana one screen, links between all three
```
⭐ *"Metrics → exemplar → trace → logs, joined by trace_id."*
⭐ Traces are per **request**, not per user. Span = one step. Production samples (tail sampling: keep errors + slow).
⭐ **Cardinality** = unique label combos in metrics. Never put user/trace IDs in metric labels.

**Reading logfmt logs**
```text
read: last lines first → then warn/error → per line only time + level + msg
```
⭐ Loki: `| logfmt | line_format "{{.msg}}"`.

---

## Commands you used (with what each part does)

```bash
kubectl --context sre-lab -n <ns> get pods                       # status at a glance
kubectl -n <ns> describe pod <pod> | grep -A5 "Last State"       # how it died
kubectl -n <ns> logs <pod> --previous | tail -20                 # last words of the dead run
kubectl describe node <node> | grep -A8 "Allocated resources"    # node overcommit
kubectl describe secret <name>                                   # key names, no values
kubectl get rs -l app.kubernetes.io/component=<svc>              # versions of a Deployment
git log --oneline -5 -- <path> ; git show <sha> ; git revert --no-edit <sha>
helm template <rel> <chart> --repo <url> --version <v> -f values.yaml   # render before push
```
`--context` picks the cluster · `-n` namespace · `--previous` dead container · `| grep -A5` match + 5 lines after.

---

## Revision order the morning of

1. Card 0 + triage ladder (2 min)
2. Drills 01 → 02 → 03 out loud as STAR (6 min)
3. Concept cards, read the ⭐ lines only (5 min)
4. Story 14 (1 min)
