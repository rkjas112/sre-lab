variable "region" {
  description = "AWS region. The lab account is region-locked to ap-southeast-2."
  type        = string
  default     = "ap-southeast-2"
}

variable "name" {
  description = "Name for the cluster, VPC and discovery tags."
  type        = string
  default     = "sre-lab"
}

variable "kubernetes_version" {
  description = "EKS version. Starts at 1.35 so the lab can practise 1.35 -> 1.36 -> 1.37 upgrades."
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "admin_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint. make plan passes your current IP."
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "Pass at least one CIDR, and never 0.0.0.0/0."
  }
}

variable "github_repo" {
  description = "owner/name of the lab repository (Argo CD source)"
  type        = string
  default     = "rkjas112/sre-lab"
}

variable "bucket_suffix" {
  description = "Random suffix that makes the LGTM bucket names globally unique (not a secret)"
  type        = string
  default     = "my3k6j"
}
