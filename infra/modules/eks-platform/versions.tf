# Reusable EKS platform: VPC, EKS, Karpenter, LB Controller, edge (CloudFront + WAF + ALB), LGTM storage, Argo CD.
# No provider blocks here: the caller passes them in, so the same module runs in any account and region.
terraform {
  required_version = ">= 1.15.0"

  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 6.73"
      configuration_aliases = [aws.us_east_1] # CloudFront-scoped WAF and its logs must live in us-east-1
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  # Never hardcode AZ names: take the first az_count zones of whatever region the caller's provider points at.
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)
}
