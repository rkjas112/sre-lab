# Argo CD is the only app Terraform installs. Everything else in the cluster comes from Git (gitops/apps)
# through one root Application (app-of-apps).

data "aws_secretsmanager_secret_version" "argocd_repo_key" {
  secret_id = "sre-lab/argocd-repo-key" # created in infra/base; read-only deploy key on GitHub
}

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.18.2"
  wait             = true
  timeout          = 600

  values = [yamlencode({
    global = {
      # Argo CD manages Karpenter's NodePool, so it must not depend on Karpenter nodes to run.
      nodeSelector = { role = "system" }
      tolerations  = [{ key = "CriticalAddonsOnly", operator = "Exists" }]
    }
    dex           = { enabled = false } # no SSO in the lab; admin login via port-forward only
    notifications = { enabled = false }
    configs = {
      params = { "server.insecure" = true } # TLS is irrelevant behind kubectl port-forward
      cm = {
        "timeout.reconciliation" = "60s"
      }
    }
  })]

  # The deploy key goes in as a sensitive value: it never appears in plan output.
  set_sensitive = [{
    name  = "configs.repositories.sre-lab.sshPrivateKey"
    value = data.aws_secretsmanager_secret_version.argocd_repo_key.secret_string
  }]
  set = [
    { name = "configs.repositories.sre-lab.url", value = "git@github.com:${var.github_repo}.git" },
    { name = "configs.repositories.sre-lab.type", value = "git" },
  ]

  depends_on = [module.eks]
}

resource "helm_release" "argocd_root" {
  name       = "argocd-root"
  namespace  = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.8"

  values = [yamlencode({
    applications = {
      root = {
        namespace = "argocd"
        project   = "default"
        source = {
          repoURL        = "git@github.com:${var.github_repo}.git"
          targetRevision = "main"
          path           = "gitops/apps"
        }
        destination = { server = "https://kubernetes.default.svc", namespace = "argocd" }
        syncPolicy  = { automated = { prune = true, selfHeal = true } }
      }
    }
  })]

  depends_on = [helm_release.argocd]
}
