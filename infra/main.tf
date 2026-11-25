# The lab environment: one call to the reusable module with lab-sized inputs.
# A production environment is another folder with the same call and different inputs, e.g.
#   name = "prod-eu", region = "eu-central-1", vpc_cidr = "10.20.0.0/16",
#   single_nat_gateway = false, endpoint_public_access = false, enable_cluster_creator_admin = false
# and its own backend key, so each environment has its own state and blast radius.
module "platform" {
  source = "./modules/eks-platform"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  name               = var.name
  region             = var.region
  kubernetes_version = var.kubernetes_version
  vpc_cidr           = var.vpc_cidr
  az_count           = 3

  # Lab cost trade-offs (the module's defaults are the production values):
  single_nat_gateway               = true # one NAT for all AZs
  endpoint_public_access           = true # API reachable from admin_cidrs only
  admin_cidrs                      = var.admin_cidrs
  enable_cluster_creator_admin     = true # the lab role is cluster-admin
  control_plane_log_retention_days = 7
  system_node_instance_types       = ["c7i-flex.large"] # free plan: only Free Tier eligible types launch
  system_node_min_size             = 2
  system_node_max_size             = 3
  system_node_desired_size         = 2
  system_node_update_strategy      = "MINIMAL" # 16 vCPU quota: no room to surge (drill S11)

  github_repo   = var.github_repo
  bucket_suffix = var.bucket_suffix
}
