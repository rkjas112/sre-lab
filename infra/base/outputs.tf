output "argocd_deploy_key_public" {
  description = "Add to GitHub as a read-only deploy key"
  value       = tls_private_key.argocd_repo.public_key_openssh
}

output "gha_role_arn" {
  value = aws_iam_role.gha_ecr_push.arn
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.svc : k => r.repository_url }
}

output "postgres_secret_arn" {
  value = aws_secretsmanager_secret.postgres.arn
}

output "argocd_repo_key_secret_arn" {
  value = aws_secretsmanager_secret.argocd_repo_key.arn
}

output "gha_tf_plan_role_arn" {
  value = aws_iam_role.gha_tf_plan.arn
}
