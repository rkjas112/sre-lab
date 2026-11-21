# Question map: external question lists → this lab

Where each question is answered from first-hand work in sre-lab.

## Source 1: Capgemini DevOps Engineer interview (29 questions)

LinkedIn article by Arvind Verma, published 2026-11-21. These are the article's question topics, paraphrased. It's a curated write-up, not a transcript, so treat it as "commonly asked", not "guaranteed".

✅ covered by something we built or solved · 🟡 partly / planned drill · ❌ gap (add)

| # | Question (paraphrased) | Status | Where in the lab |
|---|---|---|---|
| 1 | Request flow, browser → pod | ✅ | Flow artifact; our path is CloudFront → WAF → ALB → TargetGroupBinding → Envoy → pod (no Ingress object: know why) |
| 2 | TCP vs UDP, where used | 🟡 | DNS on UDP/53 in drill 8 (CoreDNS); escbash networking |
| 3 | How DNS resolution works | 🟡 | Drill 8, N4 (Route 53 private zone, ndots, TTL) |
| 4 | Debug high CPU / memory / disk on Linux | ❌ | Add: SSM into a node, `top`/`free`/`df -i`/`iostat` drill |
| 5 | Load balancer vs reverse proxy vs Ingress | ✅ | ALB (LB) + Envoy frontend-proxy (reverse proxy) + LB Controller |
| 6 | What happens on `docker run` | ❌ | Theory; tie to drill 13 (wrong-arch image) |
| 7 | CMD vs ENTRYPOINT | ❌ | Add: read `src/checkout/Dockerfile`, break the entrypoint (exit 127) |
| 8 | CrashLoopBackOff debugging | ✅ | **Drill 01** |
| 9 | Deployment vs StatefulSet vs DaemonSet vs Job | ✅ | All four run here: shop (Deployment), Mimir/Loki/Tempo (StatefulSet), collector agent (DaemonSet, story 13), db-password-sync (Job) |
| 10 | Readiness vs liveness probe | 🟡 | Drill 01 prevention; drill 6 |
| 11 | Pods Running but users get 503 | 🟡 | Drill 6, N1 (target health, endpoints) |
| 12 | Service discovery | 🟡 | Drill 7, drill 8 |
| 13 | ConfigMaps and Secrets across environments | ✅ | Secrets Manager → ESO → Secret, Reloader; drill I3 |
| 14 | Your CI/CD pipeline end to end | ✅ | Phase 6: buildx → Trivy → ECR by digest via OIDC → Git → Argo CD |
| 15 | Zero-downtime deployments | 🟡 | D5, drill 6 |
| 16 | Speed up a 25-minute pipeline | ❌ | Add: buildx layer cache (`cache-from: type=gha`), path filters, parallel matrix (we already build per service) |
| 17 | Rollback when a deploy fails | ✅ | Drill 01 (`git revert`), drill 9 (Argo CD) |
| 18 | Secrets in CI/CD | ✅ | GitHub OIDC, no keys (story 4) |
| 19 | Terraform state locking | ✅ | S3 `use_lockfile`; drill 12 (stuck lock) |
| 20 | `count` vs `for_each` | ✅ | `for_each` over ECR repos and LGTM buckets |
| 21 | Migrate state without recreating | 🟡 | Story 8 (`terraform import`); add `moved` blocks / `state mv` |
| 22 | Terraform drift | 🟡 | Drill 12 |
| 23 | Module structure for multiple environments | 🟡 | Two roots (base / cluster); D2 multi-account |
| 24 | IAM role vs policy | ✅ | Pod Identity roles; story 8 (inline vs managed policy) |
| 25 | VPC, subnets, NAT, IGW | ✅ | Our VPC; D7, N5 |
| 26 | Logs vs metrics vs traces | ✅ | LGTM, trace ↔ logs links |
| 27 | Sudden latency spike | 🟡 | Checkout p95 alert; drill 10 (traces) |
| 28 | Monitoring and alerting strategy | ✅ | 3 SLO alert rules, golden signals |
| 29 | A production issue you resolved | ✅ | Drill pages + build stories |

**Gaps to add:** 4 (Linux node resources), 6 + 7 (container internals, entrypoint), 16 (pipeline speed), 21 (state moves).

## Source 2: "DevOps Engineer, 1st round" (20 questions)

Pasted by Rohit on 2026-11-21 from a social post; the original author and company are unknown, so "being asked right now" is unverified. Overlaps heavily with source 1. Only what's new or different is mapped here; the rest points to source 1's row.

| # | Question (paraphrased) | Status | Where in the lab |
|---|---|---|---|
| 1 | CI/CD commit → production | ✅ | = S1 #14 |
| 2 | What happens when a container runs | ❌ | = S1 #6 |
| 3 | **How the scheduler places pods** | 🟡 | Story 13 (DaemonSet pod pinned, preemption, PriorityClass); taints/tolerations + nodeSelector on system nodes; Karpenter reacting to Pending pods (drill 16) |
| 4 | CrashLoopBackOff | ✅ | **Drill 01** |
| 5 | Readiness vs liveness | 🟡 | = S1 #10 |
| 6 | **K8s architecture: API server, scheduler, etcd, controllers** | ❌ | Add: draw it, mapped to EKS (AWS runs the control plane; we see it via audit logs in CloudWatch) |
| 7 | Service discovery | 🟡 | = S1 #12 |
| 8 | **What `kubectl apply` does internally** | ❌ | Add: authn → authz (access entries/RBAC) → admission → etcd → controllers reconcile; client-side vs server-side apply (we use SSA in Argo CD) |
| 9 | Deployment vs StatefulSet vs DaemonSet | ✅ | = S1 #9 |
| 10 | Config across environments | ✅ | = S1 #13; Helm values per env |
| 11 | **Terraform state + dependency graph** | 🟡 | S3 state with native lock; implicit deps vs `depends_on` (helm_release → module.eks) |
| 12 | Terraform drift | 🟡 | Drill 12 |
| 13 | IaC for multiple environments | 🟡 | = S1 #23; D2 |
| 14 | DNS step by step | 🟡 | = S1 #3 |
| 15 | **L4 vs L7 load balancer** | ✅ | ALB (L7: path rules, header check, WAF) vs NLB (L4); our ALB rule forwards only with CloudFront's secret header |
| 16 | Slow under load: find the bottleneck | 🟡 | = S1 #27; drill 3 (HPA), D4 |
| 17 | Monitoring and alerting design | ✅ | = S1 #28 |
| 18 | **Secure service-to-service auth** | 🟡 | Pod Identity / IRSA for pod → AWS; gap for pod → pod: mTLS (service mesh), NetworkPolicy (drill 7) |
| 19 | Zero-downtime deploys | 🟡 | = S1 #15; drill 02 showed the rolling-update math |
| 20 | Prod down: debug step by step | ✅ | [triage-guide.md](../triage-guide.md); drills 01, 02 |

**New gaps from source 2:** #6 control-plane architecture, #8 `kubectl apply` internals, #18 pod-to-pod auth (mTLS).

## Source 3: TechOps Examples "Kubernetes use cases" posts (LinkedIn)

Topic lists from a newsletter author's posts (not interview questions), shared by Rohit on 2026-11-21. Used as a Kubernetes coverage checklist.

| Topic | Status | Where in the lab |
|---|---|---|
| Liveness probes | 🟡 | Drill 01 follow-up (readiness + liveness on product-catalog); B2 |
| Autoscaling: HPA, cluster autoscaler | 🟡 | Karpenter (our cluster autoscaler) proven at setup; B4 (HPA), drill 16 (NodePool limit) |
| What breaks first in multi-cluster GitOps | 🟡 | Single cluster today; D2 whiteboard (app-of-apps per cluster, ApplicationSets) |
| Deployments and Services | ✅ | Drills 01, 02 (ReplicaSets, rollout maths, endpoints) |
| OOMKilled | 🟡 | B1 |
| ImagePullBackOff | 🟡 | B8, D-4 (NAT blackhole); alert `container-waiting` covers it |
| Protecting with namespaces (RBAC, quotas, NetworkPolicy) | ❌ | Add: ResourceQuota + LimitRange drill; I5 (RBAC); B7 (NetworkPolicy) |
| Air-gapped clusters | ❌ | Whiteboard only: VPC endpoints for ECR/S3/STS, ECR pull-through cache, no NAT (ties to D7) |
| Resource quotas | ❌ | Same as namespaces row |
| How a pod is deleted (SIGTERM → grace period → SIGKILL) | 🟡 | C2 (preStop, terminationGracePeriodSeconds, 502s during deploy); theory E3 (PID 1 signals) |
| Node NotReady | 🟡 | Drill 11; alert `node-not-ready` |
| Node DiskPressure | ❌ | Add: fill a node's disk, watch eviction (pairs with E4 Linux disk) |
| Kubernetes architecture | ✅ | theory-answers E1 |
| Unhealthy DaemonSets | ✅ | Story 13 (collector agent couldn't fit; PriorityClass) |
| CreateContainerError / RunContainerError | 🟡 | B8 (bad entrypoint) |
| CreateContainerConfigError | ✅ | **Drill 02** |
| pod.yaml structure | ✅ | Every drill's `describe` reading |

**New gaps from source 3:** ResourceQuota/LimitRange, node DiskPressure, air-gapped design.
