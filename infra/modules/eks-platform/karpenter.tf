# Karpenter: AWS side (IAM, SQS interruption queue, EventBridge rules) from the EKS module's submodule,
# controller from Helm. NodePool and EC2NodeClass live in gitops/platform/karpenter (Argo CD).

module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "21.30.2"

  cluster_name = module.eks.cluster_name
  namespace    = "kube-system"

  # Controller IAM through Pod Identity
  create_pod_identity_association = true

  # The controller policy is ~7 KB: over the 6,144-character limit for managed policies,
  # under the 10,240 limit for inline role policies.
  enable_inline_policy = true

  # Fixed node role name so the EC2NodeClass in Git can reference it
  node_iam_role_use_name_prefix = false
  node_iam_role_name            = "${var.name}-karpenter-node"
  node_iam_role_additional_policies = {
    # Session Manager shell on nodes instead of SSH keys
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}

resource "helm_release" "karpenter" {
  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = "1.14.4" # LTS line; 1.15 is needed before EKS 1.37 (drill 20)
  wait       = true

  values = [yamlencode({
    replicas = 2
    serviceAccount = {
      name = module.karpenter.service_account
    }
    settings = {
      clusterName       = module.eks.cluster_name
      interruptionQueue = module.karpenter.queue_name
    }
    # Karpenter must never run on nodes it manages: pin it to the managed system node group.
    nodeSelector = { role = "system" }
    tolerations  = [{ key = "CriticalAddonsOnly", operator = "Exists" }]
    controller = {
      resources = {
        requests = { cpu = "200m", memory = "512Mi" }
        limits   = { memory = "512Mi" }
      }
    }
  })]

  depends_on = [module.eks]
}
