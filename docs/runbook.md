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

(to be filled in when created)

### 0.4 Terraform state bucket

(to be filled in when created)
