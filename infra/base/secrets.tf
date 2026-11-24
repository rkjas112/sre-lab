# Secrets live in AWS Secrets Manager, never in Git.
# Note: generated values are also in the Terraform state, which is why the state bucket is private and encrypted.

# Argo CD reads the private repo with a read-only GitHub deploy key.
resource "tls_private_key" "argocd_repo" {
  algorithm = "ED25519"
}

resource "aws_secretsmanager_secret" "argocd_repo_key" {
  name                    = "sre-lab/argocd-repo-key"
  description             = "Read-only GitHub deploy key for Argo CD"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "argocd_repo_key" {
  secret_id     = aws_secretsmanager_secret.argocd_repo_key.id
  secret_string = tls_private_key.argocd_repo.private_key_openssh
}

# Shop database credentials, synced into the cluster by External Secrets Operator.
# superuser_password: used by Postgres only on first start (empty data dir).
# app_password: the application user's password; a post-sync Job applies it with ALTER USER, so rotating it
# in Secrets Manager and re-syncing rotates it in the database (drill I3).
resource "random_password" "postgres_superuser" {
  length  = 32
  special = false
}

resource "random_password" "postgres_app" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "postgres" {
  name                    = "sre-lab/postgres"
  description             = "Shop PostgreSQL credentials"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "postgres" {
  secret_id = aws_secretsmanager_secret.postgres.id
  secret_string = jsonencode({
    superuser_password = random_password.postgres_superuser.result
    app_user           = "astronomy_user"
    app_password       = random_password.postgres_app.result
  })
}

# Grafana admin login, synced into the cluster by External Secrets. Without it the Grafana chart generates a
# new random password on every Argo CD render (Argo renders without Helm's lookup), so the login kept changing.
resource "random_password" "grafana_admin" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "grafana_admin" {
  name                    = "sre-lab/grafana-admin"
  description             = "Grafana admin login (synced by External Secrets)"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "grafana_admin" {
  secret_id = aws_secretsmanager_secret.grafana_admin.id
  secret_string = jsonencode({
    admin-user     = "admin"
    admin-password = random_password.grafana_admin.result
  })
}
