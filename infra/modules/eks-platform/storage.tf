# Object storage for the LGTM backends, and least-privilege Pod Identity roles for every in-cluster AWS caller.

locals {
  lgtm = ["loki", "tempo", "mimir", "pyroscope"] # pyroscope = profiles, the 4th signal
}

resource "aws_s3_bucket" "lgtm" {
  for_each = toset(local.lgtm)
  # Fixed, non-secret names so gitops/ values can reference them without the account ID.
  bucket        = "${var.name}-${each.key}-${var.bucket_suffix}"
  force_destroy = true # telemetry is disposable; make down empties and removes it
}

resource "aws_s3_bucket_public_access_block" "lgtm" {
  for_each                = aws_s3_bucket.lgtm
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Encryption in transit is mandatory: any request over plain HTTP is denied, even with valid credentials.
data "aws_iam_policy_document" "lgtm_tls_only" {
  for_each = aws_s3_bucket.lgtm
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [each.value.arn, "${each.value.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "lgtm" {
  for_each   = aws_s3_bucket.lgtm
  bucket     = each.value.id
  policy     = data.aws_iam_policy_document.lgtm_tls_only[each.key].json
  depends_on = [aws_s3_bucket_public_access_block.lgtm]
}

resource "aws_s3_bucket_lifecycle_configuration" "lgtm" {
  for_each = aws_s3_bucket.lgtm
  bucket   = each.value.id
  rule {
    id     = "expire-14d"
    status = "Enabled"
    filter {}
    expiration { days = 14 }
  }
}

# One role per backend, allowed only on its own bucket.
module "lgtm_pod_identity" {
  source   = "terraform-aws-modules/eks-pod-identity/aws"
  version  = "2.11.0"
  for_each = aws_s3_bucket.lgtm

  name                 = "${var.name}-${each.key}"
  attach_custom_policy = true
  policy_statements = [
    {
      sid       = "Bucket"
      actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
      resources = [each.value.arn]
    },
    {
      sid       = "Objects"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      resources = ["${each.value.arn}/*"]
    }
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "observability"
      service_account = each.key
    }
  }
}

# External Secrets Operator: read only the shop's Postgres secret.
data "aws_secretsmanager_secret" "postgres" {
  name = "${var.name}/postgres"
}

# Gmail SMTP credentials for Grafana alert emails. Created by hand with the CLI (the value never
# touches Terraform state); Terraform only references it to grant ESO read access.
data "aws_secretsmanager_secret" "grafana_smtp" {
  name = "${var.name}/grafana-smtp"
}

data "aws_secretsmanager_secret" "grafana_admin" {
  name = "${var.name}/grafana-admin"
}

module "eso_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.11.0"

  name                           = "${var.name}-external-secrets"
  attach_external_secrets_policy = true
  external_secrets_secrets_manager_arns = [
    data.aws_secretsmanager_secret.postgres.arn,
    data.aws_secretsmanager_secret.grafana_smtp.arn,
    data.aws_secretsmanager_secret.grafana_admin.arn,
  ]
  external_secrets_create_permission = false

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "external-secrets"
      service_account = "external-secrets"
    }
  }
}

output "lgtm_buckets" {
  value = { for k, b in aws_s3_bucket.lgtm : k => b.bucket }
}

output "frontend_target_group_arn" {
  value = aws_lb_target_group.frontend.arn
}

output "cloudfront_url" {
  value = "https://${aws_cloudfront_distribution.shop.domain_name}"
}
