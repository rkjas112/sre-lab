module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Public API only from the admin's IP; nodes use the private endpoint.
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.admin_cidrs
  endpoint_private_access      = true

  # Control-plane logs: audit (who did what) and authenticator (who got in) for the security drills.
  # "api" is dropped: it is the noisiest type and CloudWatch bills per GB ingested.
  enabled_log_types                      = ["audit", "authenticator"]
  cloudwatch_log_group_retention_in_days = 7

  # Whoever runs apply (the lab role) gets cluster-admin through an access entry.
  enable_cluster_creator_admin_permissions = true

  addons = {
    vpc-cni = {
      before_compute = true # must be configured before nodes join, or they start without prefix delegation
      configuration_values = jsonencode({
        env = {
          ENABLE_PREFIX_DELEGATION = "true" # each ENI slot holds a /28 (16 IPs), so a t3.medium fits 110 pods instead of 17
          WARM_PREFIX_TARGET       = "1"
        }
      })
    }
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    coredns    = {} # tolerates CriticalAddonsOnly by default, so it lands on the system nodes

    aws-ebs-csi-driver = {
      # IAM through Pod Identity: the association is part of the add-on, no ServiceAccount annotation
      pod_identity_association = [{
        role_arn        = module.ebs_csi_pod_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
      configuration_values = jsonencode({
        controller = {
          tolerations  = [{ key = "CriticalAddonsOnly", operator = "Exists" }]
          nodeSelector = { role = "system" }
        }
      })
    }

    metrics-server = {
      configuration_values = jsonencode({
        tolerations  = [{ key = "CriticalAddonsOnly", operator = "Exists" }]
        nodeSelector = { role = "system" }
      })
    }
  }

  eks_managed_node_groups = {
    system = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["c7i-flex.large"] # free plan: only Free Tier eligible types can launch
      capacity_type  = "ON_DEMAND"

      min_size     = 2
      max_size     = 3
      desired_size = 2

      # Match the pod limit to prefix delegation (AWS's recommended cap is 110 below 30 vCPU).
      cloudinit_pre_nodeadm = [{
        content_type = "application/node.eks.aws"
        content      = <<-EOT
          apiVersion: node.eks.aws/v1alpha1
          kind: NodeConfig
          spec:
            kubelet:
              config:
                maxPods: 110
        EOT
      }]

      labels = {
        role = "system"
      }

      # Only system pods (CoreDNS, Karpenter, LB Controller, Argo CD) tolerate this.
      # Shop and observability pods go to Karpenter's Spot nodes.
      taints = {
        critical = {
          key    = "CriticalAddonsOnly"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      }
    }
  }

  # Karpenter finds the node security group by this tag.
  node_security_group_tags = {
    "karpenter.sh/discovery" = var.name
  }
}
