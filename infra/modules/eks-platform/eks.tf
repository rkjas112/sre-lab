module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Public API only from the admin's IP; nodes use the private endpoint.
  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.admin_cidrs
  endpoint_private_access      = true

  # Control-plane logs: audit (who did what) and authenticator (who got in) for the security drills.
  # "api" is dropped: it is the noisiest type and CloudWatch bills per GB ingested.
  enabled_log_types                      = ["audit", "authenticator"]
  cloudwatch_log_group_retention_in_days = var.control_plane_log_retention_days

  # Access only through EKS access entries (IAM -> Kubernetes permissions managed in the EKS API, audited in
  # CloudTrail). The legacy aws-auth ConfigMap path is off.
  authentication_mode = "API"

  # Whoever runs apply (the lab role) gets cluster-admin through an explicit access entry the module creates.
  # Production: no human admin by default; admins assume a break-glass role, everyone else gets scoped entries.
  enable_cluster_creator_admin_permissions = var.enable_cluster_creator_admin

  access_entries = {
    # On-call persona: read-only across the cluster, and no Secrets (AmazonEKSViewPolicy excludes them).
    oncall = {
      principal_arn = aws_iam_role.oncall.arn
      policy_associations = {
        view = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }

  addons = {
    vpc-cni = {
      before_compute = true # must be configured before nodes join, or they start without prefix delegation
      configuration_values = jsonencode({
        enableNetworkPolicy = "true" # the network policy agent enforces NetworkPolicy objects with eBPF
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
      instance_types = var.system_node_instance_types
      capacity_type  = "ON_DEMAND"

      # Upgrades remove an old node before adding a new one. The DEFAULT strategy surges first (up to 2 x AZs = +3
      # nodes here) and hit the account's 16 vCPU On-Demand quota in drill S11: NodeCreationFailure, rollback.
      # Production: keep DEFAULT and keep quota headroom (alert on usage); MINIMAL is for capacity-limited accounts.
      update_config = {
        max_unavailable = 1
        update_strategy = var.system_node_update_strategy
      }

      min_size     = var.system_node_min_size
      max_size     = var.system_node_max_size
      desired_size = var.system_node_desired_size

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
      # Shop and observability pods go to Karpenter's nodes.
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

# On-call persona for the RBAC drills (I5): anyone in this account allowed to assume it gets read-only
# Kubernetes access. Production: assumed through IAM Identity Center (SSO) permission sets, not account trust.
data "aws_caller_identity" "current" {}

resource "aws_iam_role" "oncall" {
  name = "${var.name}-oncall-readonly"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = "sts:AssumeRole"
    }]
  })
  max_session_duration = 3600
}

# Enough IAM to call EKS (get-token needs no permission; describe-cluster does). Nothing else.
resource "aws_iam_role_policy" "oncall" {
  name = "eks-describe"
  role = aws_iam_role.oncall.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["eks:DescribeCluster", "eks:ListClusters"], Resource = "*" }]
  })
}
