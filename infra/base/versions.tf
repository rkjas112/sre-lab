# Persistent resources: survive `make down` (ECR images, GitHub trust, secrets).
terraform {
  required_version = ">= 1.15.0"

  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.73" }
    random = { source = "hashicorp/random", version = "~> 3.9" }
    tls    = { source = "hashicorp/tls", version = "~> 4.4" }
  }

  backend "s3" {
    key          = "base/terraform.tfstate"
    region       = "ap-southeast-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "ap-southeast-2"
  default_tags {
    tags = { project = "sre-lab", owner = "rohit" }
  }
}

variable "github_repo" {
  description = "owner/name of the lab repository"
  type        = string
  default     = "rkjas112/sre-lab"
}

variable "github_oidc_subject_prefix" {
  description = "Immutable OIDC subject prefix: owner@owner_id/repo@repo_id (gh api repos/OWNER/REPO/actions/oidc/customization/sub)"
  type        = string
  default     = "rkjas112@304647394/sre-lab@1466387691"
}

variable "ecr_repos" {
  description = "Services built from source by GitHub Actions"
  type        = list(string)
  default     = ["checkout", "product-catalog"]
}
