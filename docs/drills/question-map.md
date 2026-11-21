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
