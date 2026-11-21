# AWS Load Balancer Controller. Here it only registers pod IPs into the Terraform-managed target group
# (TargetGroupBinding), so the ALB itself is in Terraform state and `make down` can never orphan it.

resource "helm_release" "aws_lbc" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.6.3"
  wait       = true

  values = [yamlencode({
    clusterName  = module.eks.cluster_name
    region       = var.region
    vpcId        = module.vpc.vpc_id
    replicaCount = 2
    serviceAccount = {
      name = "aws-load-balancer-controller"
    }
    nodeSelector = { role = "system" }
    tolerations  = [{ key = "CriticalAddonsOnly", operator = "Exists" }]
  })]

  depends_on = [module.lbc_pod_identity, module.eks]
}
