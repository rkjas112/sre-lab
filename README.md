# sre-lab: a production-style platform on EKS, built to be broken

The OpenTelemetry demo (Astronomy Shop, ~20 microservices, Kafka, Postgres) running on Amazon EKS behind
CloudFront and WAF, deployed with GitOps, observed with the Grafana LGTM stack, and then broken on purpose to
practise incident response.

```text
viewer ─HTTPS─▶ CloudFront + WAF ─secret header─▶ ALB (SG: CloudFront IPs only) ─▶ Envoy ─▶ shop services
                                                                                     │
GitHub ─push─▶ Actions: build → Trivy → ECR (OIDC, by digest) → commit digest ─▶ gitops/ ◀─ Argo CD
                                                                                     │
EKS 1.35 ── system nodes (managed, on-demand) + Karpenter nodes (on-demand, CPU-capped)
        └── Alloy / OTel collector ─▶ Loki · Tempo · Mimir (S3) ─▶ Grafana (dashboards, SLO alerts)
```

## What's in it

| Area | How it's done |
|---|---|
| IaC | Terraform, two roots: `infra/base` (persistent: ECR, GitHub OIDC, Secrets Manager) and `infra` (cluster, destroyed nightly). S3 state with native locking. |
| Network | 3-AZ VPC, private nodes, one NAT (cost trade-off), free S3 gateway endpoint, Route 53 private zone |
| Compute | EKS managed system node group + Karpenter (NodePool CPU limit as a cost cap), VPC CNI prefix delegation |
| Identity | EKS Pod Identity for every controller, IRSA for comparison, GitHub Actions via OIDC (immutable subject), no long-lived keys |
| Secrets | AWS Secrets Manager → External Secrets Operator → Kubernetes Secret, Reloader on change, KMS envelope encryption |
| Edge | CloudFront + WAF (managed rules, rate limit, internal paths blocked), ALB locked to CloudFront |
| Delivery | Argo CD app-of-apps, pinned Helm charts with values in Git, sync waves |
| CI | buildx, Trivy image gate, ECR by digest, Terraform scan with triaged, expiring exceptions |
| Observability | Loki, Tempo, Mimir on S3; Alloy; trace ↔ logs ↔ metrics links; SLO alert rules |
| Cost | `make up` / `make down` (removes controller-made resources first), Budgets alerts, tags on everything |

## Run it

```bash
make base-init base-plan base-apply   # once
make up                                # ~25-30 min
make down                              # end of every session
```

Phase-by-phase checks are in [docs/runbook.md](docs/runbook.md). Problems hit while building are written up in
[docs/interview-stories.md](docs/interview-stories.md).

## Notes
- Built on an AWS free-plan account: Spot and non–Free Tier instance types are blocked, so Karpenter runs on-demand
  `m7i-flex`/`c7i-flex` only. On a paid account the NodePool would allow Spot, more families and Graviton.
- `src/checkout` and `src/product-catalog` are vendored from the
  [OpenTelemetry demo](https://github.com/open-telemetry/opentelemetry-demo) (Apache 2.0, see `src/LICENSE-opentelemetry-demo`).
- Infrastructure code was written with AI assistance; the design, the operations and the incident drills are mine.
