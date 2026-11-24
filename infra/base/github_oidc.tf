# GitHub Actions -> AWS with OIDC: no AWS keys stored in GitHub.
# The job gets a signed token from GitHub; STS trusts it only for this repo's main branch.

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "gha_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    # Exact match: only pushes to main of this repo. Forks, PRs and other branches can't assume it (drill I1).
    # GitHub's immutable subject format embeds the numeric owner and repo IDs, so a repo deleted and
    # re-created under the same name (a "repo-jacking" attempt) does not inherit this AWS access.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_oidc_subject_prefix}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "gha_ecr_push" {
  name                 = "sre-lab-gha-ecr-push"
  assume_role_policy   = data.aws_iam_policy_document.gha_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "gha_ecr_push" {
  statement {
    sid       = "Login"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"] # this action has no resource-level scoping
  }
  statement {
    sid = "PushToLabReposOnly"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:DescribeImages",
      "ecr:DescribeImageScanFindings"
    ]
    resources = [for r in aws_ecr_repository.svc : r.arn]
  }
}

resource "aws_iam_role_policy" "gha_ecr_push" {
  name   = "ecr-push"
  role   = aws_iam_role.gha_ecr_push.id
  policy = data.aws_iam_policy_document.gha_ecr_push.json
}

# Terraform plan on pull requests: a second role, read-only, trusted only for pull_request events of this repo.
# A PR can show its plan but can never change anything; apply stays a reviewed, human step.
# Risk to know: a plan runs the PR's code (providers, data sources) with this role, so it must stay read-only
# and same-repo only (GitHub gives fork PRs no OIDC token).
data "aws_iam_policy_document" "gha_plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_oidc_subject_prefix}:pull_request"]
    }
  }
}

resource "aws_iam_role" "gha_tf_plan" {
  name                 = "sre-lab-gha-tf-plan"
  assume_role_policy   = data.aws_iam_policy_document.gha_plan_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "gha_tf_plan_readonly" {
  role       = aws_iam_role.gha_tf_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# ReadOnlyAccess can't read secret values, but refreshing the secret versions this root manages needs it.
# Scoped to exactly those secrets. (Production: keep secret values out of Terraform entirely.)
resource "aws_iam_role_policy" "gha_tf_plan_secret" {
  name = "read-managed-secrets"
  role = aws_iam_role.gha_tf_plan.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = [aws_secretsmanager_secret.argocd_repo_key.arn, aws_secretsmanager_secret.postgres.arn, aws_secretsmanager_secret.grafana_admin.arn]
    }]
  })
}
