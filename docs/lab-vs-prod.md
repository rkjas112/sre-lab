# Lab vs production

The rule: **the lab differs from production only in scale**. Where it can't, the gap is written here,
with the reason and the production answer. Audited end to end on 2026-11-24.

Legend: ✅ fixed and live · 🟡 flagged (can't fix in this account, or only scale) · ⚠️ known risk, accepted.

---

## 1. Security design, layer by layer

```
 Internet ─► CloudFront + WAF ─► (VPC origin, private) ─► internal ALB ─► Envoy pods ─► services ─► Postgres
   edge         L7 filtering         no public IP           SG: CloudFront only   NetworkPolicy default-deny
 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
 Identity:   people → access entries (API mode)   CI → GitHub OIDC (no keys)   pods → EKS Pod Identity
 Secrets:    Secrets Manager → External Secrets → K8s Secret (KMS envelope-encrypted in etcd); nothing in Git
 Workloads:  Pod Security Standards per namespace  +  admission policy (pinned images, registries, limits)
 Supply:     actions pinned by SHA → Trivy gate → SBOM + provenance → cosign sign → verify → deploy by digest
 Signals:    metrics (Mimir) · logs (Loki) · traces (Tempo) · profiles (Pyroscope), one label contract on all four
 Audit:      CloudTrail (all regions, log validation) · EKS audit logs · VPC flow logs · ALB + WAF logs
```

| Layer | What it stops | How the lab does it |
|---|---|---|
| Edge | Bots, injection, scraping, someone bypassing the WAF | CloudFront + WAF (3 AWS managed rule groups, per-IP rate limit, internal paths blocked). ALB is **internal**, reached only through a CloudFront VPC origin; its SG admits only CloudFront's VPC-origin SG; listener 403s without the secret origin header |
| Network | Lateral movement after one pod is compromised | Default-deny ingress **and** egress in every namespace; explicit allows (shop → collector, agents → LGTM, ALB → Envoy only). Enforced by the VPC CNI network policy agent (eBPF). The shop's Argo CD project can't create NetworkPolicies |
| Identity: people | Shared admin, invisible access | EKS access entries only (aws-auth ConfigMap off); on-call role is read-only and can't read Secrets |
| Identity: CI | Long-lived keys leaking | GitHub OIDC, trust pinned to `main` of this repo by immutable owner/repo IDs; a separate read-only role for PR plans |
| Identity: pods | Pods using the node's role | Pod Identity per workload, one role per bucket/secret; IMDSv2 with hop limit 1 so pods can't reach node credentials |
| Secrets | Secrets in Git, stale secrets | Secrets Manager → External Secrets (Pod Identity, scoped to named secret ARNs); Reloader restarts on rotation; etcd encryption with KMS |
| Workloads | Root containers, host access, privilege escalation | Pod Security Admission: `restricted` everywhere except `otel-demo` (`baseline`, upstream images run as root) and `telemetry-agents` (`privileged`, node agents need hostPath). Our own images are distroless nonroot with read-only root fs |
| Admission | Unpinned or unknown images, pods without limits | ValidatingAdmissionPolicy (built into the API server): pinned tag/digest, approved registries, memory limit on every container. Rolled out Warn+Audit first |
| Supply chain | A moved Action tag, a poisoned image | Actions pinned by commit SHA; Trivy fails on fixable CRITICAL; images carry SBOM + SLSA provenance; signed keylessly (cosign, Sigstore, OIDC identity); the deploy job verifies the signature before committing the digest; ECR tags immutable; deploys pin digests |
| Data | Plain-HTTP access, public buckets | Every bucket: TLS-only policy, public access blocked (and blocked account-wide), SSE; EBS encrypted by default account-wide |
| Audit | "Who did this?" | CloudTrail multi-region with log file validation; EKS audit + authenticator logs; VPC flow logs (parquet) and ALB access logs in a 30-day log bucket; WAF logs |
| GitOps | A team deploying outside its lane | Argo CD AppProjects (platform / observability / shop / bootstrap): allowed repos, namespaces and cluster-scoped kinds |

---

## 2. Fixed today (2026-11-24)

| Area | Before | Now |
|---|---|---|
| Log collection | 1 Alloy pod reading logs through the API server | Alloy DaemonSet tailing `/var/log/pods` (read-only hostPath), state on the node so restarts lose nothing; secrets scrubbed before storage |
| Node metrics | kubelet/cAdvisor through the API server proxy | Each agent scrapes its own node's kubelet on :10250; cAdvisor filtered to the series we use |
| Agent placement | OTel collector inside the app namespace | Collector and Alloy in `telemetry-agents`, the only privileged namespace |
| Metric labels | OTel metrics had no pod/namespace labels | Kubernetes resource attributes promoted in Mimir |
| Tenancy | Loki/Mimir/Tempo single-tenant | `X-Scope-OrgID` on every write and read |
| Paging | "error ratio > 5% for 5m" | Multi-window burn-rate (14.4x/1h+5m page, 6x/6h+30m page, 1x/3d+6h ticket), 99.5% SLO |
| Routing | Pages and tickets to the same inbox, one page per namespace | `severity=page` → on-call, `severity=ticket` → ticket queue; grouped by alert name (one incident = one page) |
| Meta-monitoring | Nothing watched the monitoring stack | Alerts: component down, no spans, no logs (NoData alerts here) |
| Runbooks | None | `docs/runbooks/`, linked from every rule |
| Pod Security | No labels | Per-namespace levels (above); LGTM, ESO, Reloader, Postgres, our services meet `restricted` |
| Network | No NetworkPolicies, enforcement off | Default-deny + allows; VPC CNI enforcement on |
| Admission | None | ValidatingAdmissionPolicy (Warn+Audit, then Deny) |
| Images | 7 init containers on `busybox:latest` from Docker Hub; Postgres from Docker Hub | Pinned digests from ECR Public |
| Limits | ~20 containers without memory limits | Every container has one |
| Postgres | Deployment + RWO volume: every rollout deadlocked | StatefulSet (old pod stops first), same volume |
| Argo CD | Everything in `default` project, no resource limits | AppProjects, root app in `bootstrap`, limits on every component |
| Edge | Internet-facing ALB locked to CloudFront IP ranges | Internal ALB behind a CloudFront VPC origin |
| Audit logs | No flow logs, no ALB logs, no CloudTrail trail | All three |
| Account guardrails | — | EBS encryption by default, S3 account-level public access block |
| EKS auth | `API_AND_CONFIG_MAP` | `API` only; read-only on-call access entry |
| Karpenter AMI | `al2023@latest` | Pinned version, promoted by a Git change |
| CI | Actions by tag, workflow-wide write permissions, no attestations | SHA pins, per-job least privilege, SBOM + provenance, cosign sign + verify |
| Terraform | No plan on PRs | Read-only PR plan for `infra/base` |
| Grafana login | Chart regenerated the admin password on every render | From Secrets Manager via External Secrets |

### Added 2026-11-25

| Area | Before | Now |
|---|---|---|
| Label contract | Signals didn't say which cluster/env/region/AZ they came from | `k8s_cluster_name`, `deployment_environment_name`, `cloud_region`, `cloud_account_id`, `cloud_availability_zone` on metrics, logs and profiles (OTel semantic-convention names, so one dashboard variable works for every source) |
| Profiling | None (the 4th signal missing) | Grafana Pyroscope on S3 (own bucket + Pod Identity role, tenant header, read-only root fs); eBPF profiler as a **separate** privileged DaemonSet so the log agent keeps its minimal rights; Grafana links trace → profile |
| Pending pods | No alert (a Pending pod has no container, so "container waiting" can't see it) | `pods-pending` ticket after 10 minutes, with a runbook (scheduler events, Karpenter logs in Loki, PVC AZ) |
| Latency view | p95 alert only; p99 only in Explore | "Service overview" dashboard from Git: rate, error ratio, p50/p95/p99, and the service's CPU flame graph, with env/region/cluster variables |

Found while fixing (good stories): the Postgres RWO deadlock on a rolling update; Alloy crashing on the read-only
root filesystem; the AppProject correctly blocking an unexpected CRD; a database cutover causing a short
checkout outage that the new burn-rate page caught (planned DB changes need a window or blue/green);
Pyroscope crashing on the read-only root filesystem (needs a writable /tmp emptyDir); the profiler seeing 30
targets but sending 0 profiles because Kubernetes' container IDs carry a `containerd://` prefix.

---

## 3. Flagged: can't be the same here

### Scale only (same design, smaller numbers)

| Lab | Production | Say |
|---|---|---|
| Loki SingleBinary, Mimir monolithic, Tempo single, Pyroscope single binary, replication factor 1 | Distributed / simple-scalable mode, RF=3 across 3 AZs, memcached caches | "Same components and config; prod runs them distributed with RF 3." |
| 1 NAT gateway | NAT per AZ (or central egress VPC) | "One NAT is an AZ single point of failure; prod has one per AZ." |
| Cluster destroyed nightly | Long-lived, upgraded in place | — |
| 7-day telemetry, 30-day logs, 90-day CloudTrail | Retention by data class (e.g. 30d hot, 1y archive, object lock) | — |
| Small instance mix, CPU limit 10 | Larger pools, Spot + on-demand, Graviton | — |

### Blocked by this account (free plan or its SCP)

| Gap | Why | Production |
|---|---|---|
| No Spot, only 2 instance types | Free plan | Spot mix + many families |
| No AWS Organizations / Control Tower / SCPs of our own | Joining would leave the free plan | Multi-account (security, log archive, shared network, workloads) |
| No IAM Access Analyzer | The account's SCP denies it | Org-wide analyzer |
| No GuardDuty / Security Hub / Config | Cost and plan limits | All three, delegated admin in the security account |
| No AWS FIS | Free plan | Chaos experiments with FIS |

### Needs something the lab doesn't have

| Gap | Missing | Production |
|---|---|---|
| CloudFront default certificate, HTTP on CloudFront→ALB (inside the VPC now) | A domain | ACM certificates, HTTPS end to end, TLS 1.2+ policy |
| Public EKS endpoint (IP allow-listed) | VPN / bastion | Private endpoint only; access via SSM/VPN |
| Grafana and Argo CD admin logins over port-forward | An identity provider | SSO (OIDC) with group-based RBAC; admin = break-glass only |
| Alerts by email | PagerDuty/Opsgenie | Paging tool with rotations, escalation, acknowledgement |
| No dead-man's switch outside the cluster | An external heartbeat service | Always-firing Watchdog alert to Healthchecks/Opsgenie heartbeat |
| PR plan only for `infra/base` | A runner inside the VPC | Atlantis / self-hosted runners planning every root |
| No admission-time signature check | An extra controller | Kyverno or Sigstore policy-controller verifying cosign signatures (lab verifies in CI) |
| Profiles linked to traces by service + time, not by exact span | Pyroscope SDK in each service | SDK span profiles (`pyroscope.profile.id` on spans) for Go/Java services, eBPF for the rest |
| One account, one region, one cluster | Budget | Hub-and-spoke: observability account, per-region write path, one Grafana (see the LGTM guide, section 5c) |
| Tenant taken from the client's header | A gateway | Auth gateway maps each agent's credential to its tenant and overwrites the header |
| No egress FQDN filtering (NetworkPolicy allows 443 out) | Network Firewall / proxy | Egress through a firewall or proxy with an allow-list; VPC endpoints |
| Postgres and Kafka in-cluster | Budget | RDS Multi-AZ (PITR), MSK |

### Known risks, accepted with a reason

| Risk | Why accepted | Production |
|---|---|---|
| Some demo images run as root (`otel-demo` is `baseline`) | Upstream images | Rebuild as non-root, then `restricted` |
| Demo's monitoring DB user keeps its default password | Upstream demo config | Rotated from Secrets Manager like the app user |
| Generated passwords pass through Terraform state | Lab convenience | Values created outside Terraform, or Secrets Manager-generated with rotation Lambdas |
| Secrets have a 0-day recovery window, no automatic rotation | Nightly rebuild | 7–30 day recovery, rotation schedules |
| SSE-S3 instead of customer-managed KMS keys | Cost, disposable data | SSE-KMS where data classification requires key control |
| Kubelet serving certificates not verified when scraping | EKS default self-signed certs | Kubelet serving certs from the cluster CA |
| Collector's ClusterRole includes cluster-wide lease writes | Upstream chart | A namespaced Role for leader election |
| eBPF profiler runs privileged with host PID | Needed to load eBPF programs | Same, plus runtime detection (Falco / GuardDuty runtime monitoring) watching privileged pods |
| `api` control-plane log type off | CloudWatch cost | All five log types |
| Demo chart deploys `opentelemetry-collector` and Grafana/Loki charts marked deprecated upstream | Upstream | Track the replacement charts |
