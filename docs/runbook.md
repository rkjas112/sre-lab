# Runbook

All commands use the `lab` profile in ap-southeast-2.

```bash
export AWS_PROFILE=lab AWS_REGION=ap-southeast-2
```

If credentials have expired:

```bash
aws login --profile lab --region ap-southeast-2
```

## Phase 0: prerequisites

### 0.1 Tools and identity

```bash
terraform version; aws --version; kubectl version --client; helm version; argocd version --client; gh --version
aws sts get-caller-identity
```

Check: the ARN is `AccountFullAccessRole` in the lab account, not root.

### 0.2 Free-plan credits and quotas

```bash
aws freetier get-account-plan-state --region us-east-1
aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A   # on-demand standard vCPU
aws service-quotas get-service-quota --service-code ec2 --quota-code L-34B43A08   # Spot standard vCPU
```

Check: plan is FREE and ACTIVE; on 2026-11-21 there were $199.92 in credits, 16 on-demand and 32 Spot vCPU.

### 0.3 Budget alerts

Budget `sre-lab`: $100 a month on gross usage (credits and refunds excluded, so it fires even though credits pay). Emails at 50% actual ($50), 100% actual ($100) and 100% forecasted. Created with `aws budgets create-budget` (Budgets is a us-east-1 API).

```bash
aws budgets describe-budget --region us-east-1 --account-id <account-id> --budget-name sre-lab
```

### 0.4 Terraform state bucket

```bash
./scripts/bootstrap-state.sh
```

Creates `sre-lab-tfstate-<account-id>` in ap-southeast-2: versioned, SSE-S3 encrypted, all public access blocked, HTTPS-only bucket policy, old versions expire after 30 days, tagged. Rerunning it is safe. Terraform locks state with `use_lockfile = true` (S3 native locking), so there is no DynamoDB table. `make down` never deletes this bucket.

## Everyday

```bash
make up      # init + plan + apply + kubeconfig; Argo CD then syncs everything in gitops/ (~25-30 min)
make down    # removes controller-made resources first, then terraform destroy (keeps state bucket + infra/base)
```

Persistent layer (ECR, GitHub OIDC role, Secrets Manager), applied once:

```bash
make base-init base-plan base-apply
```

## Phase 1: network and EKS
`make init plan apply kubeconfig`
Check: `kubectl get nodes -L topology.kubernetes.io/zone,node.kubernetes.io/instance-type` shows 2 Ready c7i-flex.large nodes in different AZs.

## Phase 2: add-ons, Karpenter, Load Balancer Controller, edge, DNS
Same `make plan apply`. Checks:
- `kubectl -n kube-system get deploy karpenter aws-load-balancer-controller` are Available.
- Scale a test deployment and watch `kubectl get nodeclaims` add an m7i/c7i-flex node, then remove it after scaling down.
- `terraform -chdir=infra output cloudfront_url` answers; `curl -m 5 http://<alb-dns>` times out (the security group admits only CloudFront's IP ranges; a CloudFront request without the secret header would get 403).

## Phase 3: Argo CD
`kubectl -n argocd port-forward svc/argocd-server 8080:80`, then open http://localhost:8080.
Password: `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`
Check: every Application is Synced and Healthy.

## Phase 4: LGTM
`kubectl -n observability port-forward svc/grafana 3000:80`, user `admin`, password:
`kubectl -n observability get secret grafana -o jsonpath='{.data.admin-password}' | base64 -d`
Check: Explore shows logs (Loki), traces (Tempo) and metrics (Mimir); the SLO folder has 3 alert rules.

## Phase 5: Astronomy Shop
Open the CloudFront URL. Checks: browse and check out an order; the trace appears in Tempo; `/feature` returns 403 (WAF).

## Phase 6: CI/CD
Change code under `src/checkout/` and push to main. GitHub Actions builds, scans with Trivy, pushes to ECR by digest and commits the digest to `gitops/shop/values.yaml`; Argo CD rolls it out. No kubectl.
