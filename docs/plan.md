# sre-lab: the full module plan

Platform built (Phases 0–6). From here everything is **guided → solo → write-up** ([drills/README.md](drills/README.md)), plus whiteboard rounds for design and theory. Each item lists the interview questions it answers (S1 = Capgemini list, S2 = "1st round" list, see [drills/question-map.md](drills/question-map.md)).

```text
Block A  Detection first      alerts that fire + page someone          ← NEXT
Block B  Kubernetes core      scheduling, probes, rollouts, DNS, netpol
Block C  Delivery             CI/CD, rollback, zero-downtime
Block D  AWS + Terraform      IAM, drift, state, networking, cost
Block E  Theory (whiteboard)  architecture, internals, Linux
Block F  Architect rounds     D1–D7 design, scale, DR, multi-account
Block G  Observability        what to watch, navigate, alert, design it centrally
```

## Interview sprint (interview may be Wed 2026-11-25; HR confirms Mon night)

Rohit is comfortable with incident management and behavioural questions. The focus is **Linux, networking, databases**. Hands-on only where a story is missing; everything else as verbal rapid-fire (Claude asks, Rohit answers out loud, Claude corrects). Questions written by Claude are labelled as Claude's.

| Day | Focus | Hands-on in the lab | Verbal |
|---|---|---|---|
| Sun 11-22 | **Linux** | `make up` first. Drill 03 solo (30 min). Real nodes via `kubectl debug node` / SSM: high CPU, memory pressure, disk full vs inodes full, deleted-but-open files, `journalctl`/`systemctl`, `ss`/`lsof` | E3, E4; K8s rapid-fire B1–B8 |
| Mon 11-23 | **Networking** | DNS: CoreDNS down (B6), `dig`/`nslookup` from a pod; connectivity ladder `ping → nc → curl -v`; 502 vs 504 at ALB (N1); security group break (N2); NAT blackhole (D-4) | E5; TCP handshake, TLS, L4/L7, `tcpdump` reading |
| Tue 11-24 | **Databases** (lab Postgres) | Connections exhausted; slow query → `EXPLAIN ANALYZE` → index; lock/blocking session; disk full | Replication + failover, backup/restore (`pg_dump` vs PITR), RDS Multi-AZ vs read replica, Aurora, connection pooling (PgBouncer); then a full mock |

Nothing is dropped; it's ordered. **Tier 1** (before Wed) is the table above plus two hands-on: D-1 (Terraform drift + stuck lock) and C3 (CI blocked by a CVE). **Tier 2** (as soon as Tier 1 is done, or if the interview is Fri or later) runs **everything else in this file and in CLAUDE.md** hands-on as originally planned: Block B (B1–B8), Block C (C1–C8, incl. Argo CD/Helm), Block D (D-2–D-6), Block G (observability G1–G7), Block A leftovers (A4–A5), failure drills 1–20, identity I1–I5, security S1–S7, networking N1–N6, cost C1–C4, then Block E and F whiteboards. Terraform, GitHub Actions and AWS design also get a 15–20 min verbal slot every day so they stay sharp meanwhile.

## Block A: detection (why didn't anything warn us?)

Finding on 2026-11-21 (see story 14): during drills 01 and 02 **no alert reached anyone**.
- Contact point is Grafana's placeholder (`example@email.com`), no SMTP: alerts can't leave Grafana.
- The 2 SLO rules show **NoData**: they query Tempo's `traces_spanmetrics_*` with label `service`, but the live series are the collector's `traces_span_metrics_*` with label `service_name`.
- The restart rule (>3 restarts in 10 min) would catch drill 01 but never drill 02: a pod stuck in CreateContainerConfigError never restarts.

| # | Work | Questions it answers |
|---|---|---|
| A1 | Fix the 2 SLO queries; prove each rule fires (break something, watch it go Firing) | S1 #27 #28, S2 #17 |
| A2 | Add rules: container waiting (`CrashLoopBackOff`, `CreateContainerConfigError`, `ImagePullBackOff`), rollout stuck (`kube_deployment_status_replicas_unavailable > 0` for 10 min), PVC pending, node not ready | S2 #20 |
| A3 | Route alerts somewhere real: email (SMTP from Secrets Manager via ESO) or Slack webhook; PagerDuty free tier optional. Severity → channel: `page` vs `ticket` | S2 #17 |
| A4 | Argo CD health in Grafana (scrape argocd metrics, alert on app Degraded > 10 min) | S2 #19 |
| A5 | Re-run drills 01 and 02 and show the alert arrives **before** the customer report | interview story |

## Block B: Kubernetes core (hands-on drills)

| # | Drill | Questions |
|---|---|---|
| ✅ 01 | CrashLoopBackOff, bad config (guided) | S1 #8, S2 #4 |
| ✅ 02 | CreateContainerConfigError, missing secret key (solo) | S1 #13, S2 #10 |
| B1 | OOMKilled + slow memory leak (flag) | S1 #4 |
| B2 | Readiness probe failing: Running but 503 | S1 #10 #11, S2 #5 |
| B3 | Pending pods: taints, nodeSelector, resources, Karpenter limit | S2 #3 |
| B4 | HPA not scaling under load | S2 #16 |
| B5 | PVC Pending / volume stuck in another AZ | S1 #9 |
| B6 | CoreDNS down, DNS failures | S1 #3 #12, S2 #7 #14 |
| B7 | Default-deny NetworkPolicy breaks calls | S2 #18 |
| B8 | Wrong-arch image, `exec format error`; bad ENTRYPOINT (exit 127) | S1 #6 #7, S2 #2 |

## Block C: delivery

| # | Drill | Questions |
|---|---|---|
| C1 | Bad release rolled back via Argo CD history vs `git revert` | S1 #17 |
| C2 | 502s during deploy; zero-downtime settings (replicas, PDB, maxUnavailable, preStop) | S1 #15, S2 #19 |
| C3 | CI blocked by a CRITICAL CVE: triage or dated exception | S1 #18 |
| C4 | Make the pipeline faster: buildx cache, path filters, matrix | S1 #16 |
| C5 | Extend CI to more services (today: checkout, product-catalog) | S1 #14, S2 #1 |
| C6 | Someone runs `kubectl edit`; Argo CD self-heals it back ("my fix keeps disappearing") | Claude-written |
| C7 | Argo CD app stuck OutOfSync / sync failed: bad YAML, missing CRD, sync-wave order | Claude-written |
| C8 | Helm chart version bump breaks a values key: `helm template` + diff before merging | Claude-written |

## Block D: AWS and Terraform

| # | Drill | Questions |
|---|---|---|
| D-1 | Console change → drift; stuck state lock | S1 #19 #22, S2 #11 #12 |
| D-2 | Rename a resource without recreating it (`moved` block, `state mv`, `import`) | S1 #21 |
| D-3 | IRSA AccessDenied (audience / namespace / SA) and Pod Identity side by side | S1 #24, S2 #18 |
| D-4 | NAT route blackholed: ImagePullBackOff, Karpenter can't launch | S1 #25 |
| D-5 | Someone bypasses CloudFront → ALB; WAF false positive | S2 #15 |
| D-6 | Cost spike in Cost Explorer; orphaned volumes after teardown | — |

## Block E: theory (whiteboard, no cluster changes)

Answers drafted in [drills/theory-answers.md](drills/theory-answers.md); we rehearse them out loud.

| # | Topic | Questions |
|---|---|---|
| E1 | Kubernetes architecture: API server, etcd, scheduler, controllers, kubelet (and what EKS manages) | S2 #6 |
| E2 | What `kubectl apply` does internally | S2 #8 |
| E3 | What `docker run` does; CMD vs ENTRYPOINT | S1 #6 #7, S2 #2 |
| E4 | Linux: high CPU / memory / disk | S1 #4 |
| E5 | TCP vs UDP; L4 vs L7; DNS step by step | S1 #2 #3, S2 #14 #15 |
| E6 | Service-to-service auth: NetworkPolicy, mTLS, workload identity | S2 #18 |
| E7 | Terraform state, dependency graph, multi-env layout | S2 #11 #13, S1 #23 |

## Block F: architect rounds

D1 production version · D2 multi-account · D3 DR · D4 10x scale · D5 zero-downtime + DB migrations · D6 identity end to end · D7 egress design. Security S1–S7, networking N1–N6, cost C1–C4 as in CLAUDE.md.

## Block G: observability (senior depth)

Questions written by Claude are labelled as Claude's, not as sourced.

| # | Work | Hands-on / whiteboard |
|---|---|---|
| G1 | **What to watch:** RED for services (rate, errors, duration), USE for nodes (utilisation, saturation, errors), K8s signals (restarts, waiting reasons, pending pods, throttling). Build a "Service overview" dashboard (fills the empty SLO folder) | Hands-on |
| G2 | **Navigate an incident:** metric spike → trace → log, on drill 01's data, then solo on a new injected failure (payment flag, drill 10) | Hands-on |
| G3 | **Alert design:** SLI / SLO / error budget, multi-window burn-rate alerts, page vs ticket, alert fatigue, runbook links | Hands-on |
| G4 | **Self-monitoring:** who watches the watchers? Drill 03 = the real tempo-0 crash; alerts on Mimir/Loki/Tempo health; a dead-man's-switch alert | Hands-on |
| G5 | **Central design across clusters / AZs / regions:** agent per cluster → central store; `cluster`/`region` labels or tenants; zone-aware replication; per-region vs global; tail sampling; retention tiers; cost; self-hosted vs Grafana Cloud vs AMP/CloudWatch | Whiteboard + add `cluster`/`region` labels here |
| G6 | **Cardinality:** a label explosion (user ID in a metric label) breaks Mimir; find it and limit it | Hands-on |
| G7 | **Senior question bank:** observability questions with model answers, rehearsed out loud | Verbal |

## Suggested order

A (detection) → G4 (drill 03) → G1–G3 → B1–B3 → E1–E2 → C1–C2 → D-1, D-3 → B6–B7 + E6 → rest. Rehearse STAR stories after each block.
