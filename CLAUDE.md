# SRE interview lab: Astronomy Shop on EKS

## Goal
Build a production-style microservices platform on AWS, then break it in realistic ways and debug it, so Rohit has first-hand stories for SRE/DevOps interviews next week. Learning beats speed: every step must be something he can explain in an interview.

## Working rules
- Rohit runs or approves every command. Before each phase, say in 2-3 lines what it builds and why; after it, give the one-line interview takeaway.
- Commits are authored by Rohit only. Never add `Co-Authored-By`, "Generated with Claude Code" or any other attribution line to commits or PR descriptions.
- No secrets in Git. No long-lived AWS keys anywhere: GitHub Actions uses OIDC; pods use EKS Pod Identity.
- Use the AWS profile `lab` (`AWS_PROFILE=lab`). Never touch other profiles or accounts.
- Check current versions before pinning (EKS, add-ons, Helm charts, Terraform providers). Pin what you choose.
- Tag every AWS resource: `project=sre-lab`, `owner=rohit`.
- Keep each phase's commands and checks in `docs/runbook.md`, in plain steps.

## Cost guardrails (budget: $199.92 in credits)
- The account is on the AWS free plan: credits are a hard cap and nothing is billed to a card, but near $0 AWS blocks creating EC2, EKS, ALB and NAT, and at $0 it closes the account. Keep a buffer; treat about $150 as the real budget. Never enable AWS Organizations or Control Tower: that moves the account to the paid plan. AWS FIS is blocked on this plan.
- Phase 0 creates AWS Budgets alerts at $50 and $100.
- Free plan limits found on 2026-11-21: Spot is denied, and EC2 only launches Free Tier eligible types (the usable ones are c7i-flex.large and m7i-flex.large, both 2 vCPU). So system nodes are 2x c7i-flex.large and Karpenter launches on-demand m7i-flex/c7i-flex only, capped by a NodePool CPU limit of 10 (account quota: 16 on-demand vCPU). Estimate about $0.80 an hour while up. On a paid account the NodePool would allow Spot, many families and Graviton. Single NAT gateway; no multi-region.
- `make down` destroys everything except the Terraform state bucket and ECR repositories; run it at the end of every day. `make up` brings it all back. Karpenter's nodes, the Load Balancer Controller's ALBs and PVC-backed EBS volumes are not in Terraform state, so `make down` first deletes the Ingresses, the PVCs and the Karpenter NodePools, waits until the ALBs, volumes and EC2 instances are gone, and only then runs `terraform destroy`. Otherwise they keep billing and block the VPC destroy.
- A free S3 gateway endpoint keeps S3 traffic (Loki, Tempo, Mimir, ECR image layers) off the NAT gateway.
- Pick an EKS version in standard support; extended support costs 6x.
- Grafana and Argo CD are reached with `kubectl port-forward`, never exposed publicly. Only the shop is public, and only through CloudFront. The demo's `/feature` (flag UI) and `/loadgen` paths are blocked at CloudFront, so the public cannot flip failure flags.
- Estimate: roughly $0.80 per hour while running (about $8 a day at 10 hours a day). Report actual spend from Cost Explorer each morning.

## Settings to confirm with Rohit before Phase 1
- AWS region: ap-southeast-2 (Sydney). The lab profile's AWS project is region-locked: projects only run in us-east-2, eu-north-1 and ap-southeast-2.
- GitHub repo for this lab: rkjas112/sre-lab (private)
- Interview date: Fri 2026-11-27, 13:30 IST (confirmed)

## Architecture
- **Terraform**, two roots. `infra/base/` is persistent and never destroyed by `make down`: ECR repositories, the GitHub OIDC provider and CI role, Secrets Manager secrets (Argo CD deploy key, Postgres credentials). `infra/` is the cluster, destroyed nightly. Its code lives in a reusable module, `infra/modules/eks-platform/` (production defaults: NAT per AZ, private API, no creator admin); `infra/main.tf` calls it once with lab-sized inputs, and `infra/moved.tf` maps the pre-module state addresses. It builds: VPC (3 AZs, 1 NAT, S3 gateway endpoint); EKS 1.35 with a managed system node group of 2x c7i-flex.large tainted CriticalAddonsOnly (Karpenter, LB Controller, Argo CD, CoreDNS, EBS CSI and metrics-server run there); add-ons VPC CNI with prefix delegation, Pod Identity agent, kube-proxy, CoreDNS, EBS CSI, metrics-server; Karpenter (Pod Identity, SQS interruption queue, EventBridge); Load Balancer Controller; the edge (ALB, target group, CloudFront, WAF in us-east-1); Route 53 private zone; LGTM S3 buckets with per-bucket Pod Identity roles; Argo CD and the root app via `helm_release`. State in S3 with native locking; `make` targets wrap everything and refresh `aws login` credentials through a repo-local credential_process profile.
- **GitOps** (`gitops/`): root Application syncs `gitops/apps/`, one Application per component with sync waves (Karpenter config and storage first, then External Secrets and Reloader, then LGTM, then the shop). Helm charts are pinned with values files in Git (multi-source Applications); Mimir (monolithic StatefulSet) and small manifests are plain YAML.
- **App**: the OpenTelemetry Demo (Astronomy Shop) Helm chart, about 15-20 services plus Kafka, a Redis-compatible cache, PostgreSQL and the load generator. Disable the chart's own Grafana, Prometheus, Jaeger and OpenSearch, and point its OpenTelemetry Collector at our LGTM stack. Run PostgreSQL as a StatefulSet on gp3 EBS so storage failures are real.
- **CI/CD** (`.github/workflows/`): `build.yaml` builds checkout and product-catalog (vendored from the demo at 3.1.0 under `src/`) with buildx, scans with Trivy (fails on fixable CRITICAL), pushes to ECR by digest through OIDC, and commits `repo@digest` into `gitops/shop/values.yaml`. `terraform-scan.yaml` runs `terraform fmt -check` and `trivy config` on `infra/`; accepted findings live in `.trivyignore.yaml` with reasons and expiry dates.
- **Observability (LGTM)**: the demo's OTel collector sends traces to Tempo, metrics to Mimir (OTLP) and logs to Loki (OTLP); one Alloy pod adds pod logs, kubelet/cAdvisor metrics and kube-state-metrics; Tempo's metrics generator writes span metrics and the service graph to Mimir; Grafana is provisioned from Git with data sources, trace-to-logs/metrics links, Kubernetes dashboards and 3 SLO alert rules.
- **Exposure (production-style edge)**: viewer -> CloudFront (default `*.cloudfront.net` domain and certificate) with WAF (internal-path block, per-IP rate limit, 3 AWS managed rule groups, logs to CloudWatch) -> internet-facing ALB owned by Terraform -> Envoy frontend-proxy pods registered by a TargetGroupBinding. The ALB security group admits only CloudFront's origin-facing prefix list, and the listener returns 403 without CloudFront's secret header. Known trade-off: without a domain the CloudFront->ALB hop is HTTP; production fix is an ACM certificate (or a CloudFront VPC origin with an internal ALB).
- **Internal DNS**: a Route 53 private hosted zone `sre-lab.internal` attached to the VPC, for internal service names (for example `postgres.sre-lab.internal`), used in the DNS drills. A public domain can be added later without redesign.
- **Edge cost**: hosted zone $0.50 a month, WAF about $1-2 for the lab week, CloudFront a few cents.

## Phases
0. Prerequisites: check tools (terraform, aws, kubectl, helm, argocd, gh), `aws sts get-caller-identity` with the `lab` profile, the free-plan credits and EC2 vCPU quotas, the budget alerts, and the state bucket.
1. Network and EKS with Terraform. Check: the system nodes are Ready, in different AZs.
2. Cluster add-ons, Karpenter, Load Balancer Controller, ECR, S3 buckets, IAM, the Route 53 private zone, and the edge (CloudFront, WAF, ALB locked to CloudFront). Check: a test app answers through the CloudFront URL, and a direct request to the ALB is refused; scaling a test deployment up adds a Karpenter Spot node, and scaling it down removes it.
3. Argo CD and the app-of-apps. Check: Argo CD shows every app Synced and Healthy.
4. LGTM stack. Check: Grafana shows logs, traces and metrics from a test pod.
5. Astronomy Shop. Check: the shop works through the ALB, traces appear in Tempo.
6. GitHub Actions pipeline. Check: a code change in one service reaches the cluster through Git, with no manual kubectl.
7. Failure drills (below).

## Failure drills
Inject the failure without telling Rohit the cause. Give only the symptom a user or an alert would show, then coach with hints, one at a time, only when he asks or is stuck for about 10 minutes. After each drill: root cause, fix, prevention, and a 2-minute interview story in STAR form. The doc entry number is the matching answer in his interview prep doc.

1. Pod in CrashLoopBackOff from a bad config value (33)
2. OOMKilled service, then a slow memory leak via the demo's feature flag (2, 4)
3. HPA not scaling under load from the load generator (41, 122)
4. PVC stuck in Pending from a broken StorageClass (113)
5. PostgreSQL pod stuck in ContainerCreating after its node is drained to another AZ (115)
6. 502s at the ALB during a deploy (22, 50)
7. Cross-namespace calls failing after a default-deny NetworkPolicy (119)
8. CoreDNS scaled down or overloaded (8, 119)
9. A bad release that has to be rolled back through Argo CD (49, 51)
10. Payment failures from the demo's feature flag, found through traces (125)
11. A node terminated by hand (36)
12. Terraform drift from a console change, and a stuck state lock (63, 65)
13. An image built for the wrong CPU architecture (120)
14. Kafka consumer lag via the demo's feature flag (74)
15. A cost spike, found in Cost Explorer (99)
16. Pods stuck Pending while Karpenter adds no node: NodePool CPU limit reached, or a missing discovery tag (doc # TBD)
17. An interruption on a Karpenter node (Spot interruption warning or scheduled maintenance), injected by sending a synthetic EC2 event to Karpenter's SQS queue, because FIS and Spot are blocked on the free plan (doc # TBD)
18. Karpenter consolidation evicting a pod that should have stayed: PodDisruptionBudget, do-not-disrupt annotation (doc # TBD)
19. EKS upgrade 1.35 -> 1.36: pre-checks (deprecated APIs, add-on and Karpenter compatibility, PDBs), control plane, add-ons, then nodes (doc # TBD)
20. EKS upgrade 1.36 -> 1.37: Karpenter 1.14 does not support 1.37, so Karpenter must be upgraded to 1.15 first; the trap is upgrading the cluster first (doc # TBD)

## Identity and secrets (built, not just discussed)
Interviewers ask this the most, so the lab builds every path for real:
- **GitHub Actions -> AWS through OIDC**: an IAM role trusted only for `repo:rkjas112/sre-lab:ref:refs/heads/main`, audience `sts.amazonaws.com`; no AWS keys in GitHub.
- **IRSA and Pod Identity side by side**: one workload uses IRSA (cluster OIDC provider, annotated ServiceAccount, AssumeRoleWithWebIdentity); the others use Pod Identity (agent add-on plus an association in EKS). Rohit must explain the differences: no per-cluster OIDC provider, trust policy reusable across clusters, association managed in the EKS API instead of on the ServiceAccount.
- **Secrets**: AWS Secrets Manager holds the Postgres password; External Secrets Operator (Pod Identity, least privilege on that one secret ARN) syncs it to a Kubernetes Secret. Nothing secret in Git. EKS secrets are also envelope-encrypted with KMS.
- **Human access**: EKS access entries; cluster-admin for the lab role, a read-only Kubernetes RBAC role for an "on-call" persona.

Identity drills:
- I1. GitHub OIDC trust too broad (`repo:*` or any branch): show how a fork or feature branch could push to ECR, then tighten it.
- I2. IRSA AccessDenied: wrong audience, namespace or ServiceAccount name in the trust policy.
- I3. Secret rotated in Secrets Manager, but the app keeps the old password: refresh interval, pod restart, Reloader.
- I4. Missing Pod Identity association: the SDK falls back to the node role and either fails or, worse, succeeds with too much access.
- I5. On-call user can't see logs or exec into pods: RBAC Role vs ClusterRole, access entry policies.

## Architect track
The interviewer is a DevOps architect, so most practice time goes here: security, networking, design and cost. Same rules as the drills above (symptom only, hints on request, STAR story after). Design rounds are verbal whiteboard sessions: Rohit draws and defends, Claude pushes back like an interviewer. Questions written by Claude are labelled as Claude's, not as sourced.

**Security**
- S1. A pod's IAM role is far too broad (s3:* on *): find it, scope it to least privilege, prove it with a denied call.
- S2. A secret committed to Git: detect it, rotate it, purge it, and prevent it (pre-commit scanning, secrets from AWS Secrets Manager via a CSI or External Secrets).
- S3. CI blocks a release on a critical CVE: triage, fix or accept the risk with a dated exception.
- S4. A Terraform scan flags a public S3 bucket and an open security group; fix both in code.
- S5. A pod runs as root with a hostPath mount: enforce Pod Security Standards (restricted) and fix the workload.
- S6. Someone hits the ALB directly, bypassing CloudFront and WAF: find it and close it.
- S7. WAF blocks legitimate checkout requests (a false positive): find the rule in WAF logs, add a scoped exception.

**Networking**
- N1. 502 and 504 errors at CloudFront: tell apart origin timeout, ALB, target health and app.
- N2. A security group or NACL change breaks node-to-pod or pod-to-RDS-style traffic.
- N3. Pods stuck ContainerCreating because the subnet ran out of IPs (prefix delegation fragmentation).
- N4. Internal name resolution fails: wrong record in the Route 53 private zone, VPC association missing, ndots and search domains, TTL caching.
- N5. NAT gateway down or route table broken: private nodes lose egress, image pulls fail.
- N6. Cross-AZ traffic: why topology-aware routing matters for latency and cost.

**Design (whiteboard)**
- D1. Take this lab to real production: multi-AZ everything, NAT per AZ, managed RDS/ElastiCache/MSK instead of in-cluster, backups, what changes and why.
- D2. Multi-account (dev/stage/prod, shared networking, security account), how Terraform and CI reach each one.
- D3. Disaster recovery: RTO/RPO targets, backup and restore vs pilot light vs active-active, what that costs.
- D4. Scale 10x for a sale: Karpenter limits, HPA and KEDA, database bottlenecks, CloudFront caching, load testing.
- D5. Zero-downtime deploys and rollback: rolling vs blue-green vs canary (Argo Rollouts), DB migrations.
- D7. Egress design, as a hands-on drill plus a whiteboard round. Hands-on: the private route table's NAT route is blackholed (simulating the single NAT's AZ failing); symptom only: new pods stuck ImagePullBackOff, Karpenter can't launch nodes, existing pods still serve. Rohit finds it and restores it. Whiteboard: defend the lab's single NAT, then redesign for production and price it: NAT gateway per AZ vs one shared vs NAT instance vs VPC endpoints only (with ECR pull-through cache), plus NAT per-GB charges, cross-AZ data charges, and a centralised egress VPC with Transit Gateway at multi-account scale.
- D6. Secrets, identity and access end to end: Pod Identity vs IRSA, OIDC for CI, SSO for humans, break-glass.

**Cost**
- C1. The bill doubled overnight: find it in Cost Explorer by service, usage type and tag.
- C2. NAT gateway data processing charges: find the traffic, fix it with VPC endpoints.
- C3. Orphaned resources after a teardown: EBS volumes, ALBs, Elastic IPs.
- C4. Right-size: requests vs actual usage, Spot vs on-demand vs Savings Plans, Graviton.

## Parked (raise later)
- Kong or another API gateway: Rohit asked to be reminded. Raise it after Phase 7 or after the interview, whichever comes first.
- KEDA scaling the Kafka consumers on lag (fits drill 14): optional, only if there's time after Phase 5.
