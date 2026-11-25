# ---- Identity and placement ----
variable "name" {
  description = "Cluster name. Also used for the VPC, discovery tags, bucket names and the Secrets Manager prefix (<name>/...)."
  type        = string
}

variable "region" {
  description = "AWS region the caller's default provider points at (used for regional service names)."
  type        = string
}

variable "kubernetes_version" {
  description = "EKS version. Stay in standard support; extended support costs 6x."
  type        = string
}

# ---- Network ----
variable "vpc_cidr" {
  description = "VPC CIDR. Must be unique per cluster so VPCs can be peered or joined by Transit Gateway later."
  type        = string
}

variable "az_count" {
  description = "How many AZs to spread subnets and nodes across. Prod: 3."
  type        = number
  default     = 3

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "Use 2 or 3 AZs (the subnet layout reserves room for 3)."
  }
}

variable "single_nat_gateway" {
  description = "true = one NAT for all AZs (cheap, non-prod). false = one NAT per AZ (prod: an AZ outage can't cut egress)."
  type        = bool
  default     = false
}

# ---- Control plane access ----
variable "endpoint_public_access" {
  description = "Expose the EKS API publicly (limited to admin_cidrs). Prod: false, reach it over VPN or SSM."
  type        = bool
  default     = false
}

variable "admin_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint (only used when endpoint_public_access = true)."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "Never open the API endpoint to 0.0.0.0/0."
  }
}

variable "enable_cluster_creator_admin" {
  description = "Give whoever runs apply cluster-admin. Prod: false; admins assume a break-glass role instead."
  type        = bool
  default     = false
}

variable "control_plane_log_retention_days" {
  description = "CloudWatch retention for EKS audit/authenticator logs."
  type        = number
  default     = 90
}

# ---- System node group (Karpenter, CoreDNS, LB Controller, Argo CD) ----
variable "system_node_instance_types" {
  description = "Instance types for the tainted system node group."
  type        = list(string)
  default     = ["m7i.large"]
}

variable "system_node_min_size" {
  type    = number
  default = 3 # one per AZ
}

variable "system_node_max_size" {
  type    = number
  default = 4
}

variable "system_node_desired_size" {
  type    = number
  default = 3
}

variable "system_node_update_strategy" {
  description = "DEFAULT surges new nodes first (needs vCPU quota headroom). MINIMAL removes before adding (quota-limited accounts)."
  type        = string
  default     = "DEFAULT"

  validation {
    condition     = contains(["DEFAULT", "MINIMAL"], var.system_node_update_strategy)
    error_message = "Must be DEFAULT or MINIMAL."
  }
}

# ---- GitOps and storage ----
variable "github_repo" {
  description = "owner/name of the GitOps repository Argo CD syncs from."
  type        = string
}

variable "bucket_suffix" {
  description = "Random suffix that makes the LGTM bucket names globally unique (not a secret)."
  type        = string
}
