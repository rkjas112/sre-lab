output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_version" {
  value = module.eks.cluster_version
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnets" {
  value = module.vpc.private_subnets
}

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --profile lab --region ${var.region} --name ${module.eks.cluster_name}"
}
