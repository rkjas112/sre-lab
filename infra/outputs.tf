output "cluster_name" {
  value = module.platform.cluster_name
}

output "cluster_version" {
  value = module.platform.cluster_version
}

output "vpc_id" {
  value = module.platform.vpc_id
}

output "private_subnets" {
  value = module.platform.private_subnets
}

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --profile lab --region ${var.region} --name ${module.platform.cluster_name}"
}

output "lgtm_buckets" {
  value = module.platform.lgtm_buckets
}

output "frontend_target_group_arn" {
  value = module.platform.frontend_target_group_arn
}

output "cloudfront_url" {
  value = module.platform.cloudfront_url
}
