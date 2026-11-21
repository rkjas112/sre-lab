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
