# Refactor into modules/eks-platform (2026-11-26): every resource kept its identity, only its address moved.
# Without these blocks Terraform would plan to destroy the old addresses and create new ones (a full rebuild).
# Safe to delete once every state that used the old layout has been applied with them.

moved {
  from = module.vpc
  to   = module.platform.module.vpc
}

moved {
  from = aws_vpc_endpoint.s3
  to   = module.platform.aws_vpc_endpoint.s3
}

moved {
  from = module.eks
  to   = module.platform.module.eks
}

moved {
  from = aws_iam_role.oncall
  to   = module.platform.aws_iam_role.oncall
}

moved {
  from = aws_iam_role_policy.oncall
  to   = module.platform.aws_iam_role_policy.oncall
}

moved {
  from = helm_release.aws_lbc
  to   = module.platform.helm_release.aws_lbc
}

moved {
  from = module.karpenter
  to   = module.platform.module.karpenter
}

moved {
  from = helm_release.karpenter
  to   = module.platform.helm_release.karpenter
}

moved {
  from = module.ebs_csi_pod_identity
  to   = module.platform.module.ebs_csi_pod_identity
}

moved {
  from = module.lbc_pod_identity
  to   = module.platform.module.lbc_pod_identity
}

moved {
  from = aws_s3_bucket.lgtm
  to   = module.platform.aws_s3_bucket.lgtm
}

moved {
  from = aws_s3_bucket_public_access_block.lgtm
  to   = module.platform.aws_s3_bucket_public_access_block.lgtm
}

moved {
  from = aws_s3_bucket_policy.lgtm
  to   = module.platform.aws_s3_bucket_policy.lgtm
}

moved {
  from = aws_s3_bucket_lifecycle_configuration.lgtm
  to   = module.platform.aws_s3_bucket_lifecycle_configuration.lgtm
}

moved {
  from = module.lgtm_pod_identity
  to   = module.platform.module.lgtm_pod_identity
}

moved {
  from = module.eso_pod_identity
  to   = module.platform.module.eso_pod_identity
}

moved {
  from = aws_route53_zone.internal
  to   = module.platform.aws_route53_zone.internal
}

moved {
  from = aws_route53_record.alb
  to   = module.platform.aws_route53_record.alb
}

moved {
  from = random_password.origin_secret
  to   = module.platform.random_password.origin_secret
}

moved {
  from = aws_security_group.alb
  to   = module.platform.aws_security_group.alb
}

moved {
  from = aws_vpc_security_group_ingress_rule.alb_from_cloudfront
  to   = module.platform.aws_vpc_security_group_ingress_rule.alb_from_cloudfront
}

moved {
  from = aws_vpc_security_group_egress_rule.alb_to_pods
  to   = module.platform.aws_vpc_security_group_egress_rule.alb_to_pods
}

moved {
  from = aws_vpc_security_group_ingress_rule.pods_from_alb
  to   = module.platform.aws_vpc_security_group_ingress_rule.pods_from_alb
}

moved {
  from = aws_lb.public
  to   = module.platform.aws_lb.public
}

moved {
  from = aws_cloudfront_vpc_origin.alb
  to   = module.platform.aws_cloudfront_vpc_origin.alb
}

moved {
  from = aws_lb_target_group.frontend
  to   = module.platform.aws_lb_target_group.frontend
}

moved {
  from = aws_lb_listener.http
  to   = module.platform.aws_lb_listener.http
}

moved {
  from = aws_lb_listener_rule.from_cloudfront
  to   = module.platform.aws_lb_listener_rule.from_cloudfront
}

moved {
  from = aws_cloudfront_distribution.shop
  to   = module.platform.aws_cloudfront_distribution.shop
}

moved {
  from = aws_wafv2_web_acl.edge
  to   = module.platform.aws_wafv2_web_acl.edge
}

moved {
  from = aws_cloudwatch_log_group.waf
  to   = module.platform.aws_cloudwatch_log_group.waf
}

moved {
  from = aws_wafv2_web_acl_logging_configuration.edge
  to   = module.platform.aws_wafv2_web_acl_logging_configuration.edge
}

moved {
  from = module.grafana_pod_identity
  to   = module.platform.module.grafana_pod_identity
}

moved {
  from = aws_s3_bucket.logs
  to   = module.platform.aws_s3_bucket.logs
}

moved {
  from = aws_s3_bucket_public_access_block.logs
  to   = module.platform.aws_s3_bucket_public_access_block.logs
}

moved {
  from = aws_s3_bucket_ownership_controls.logs
  to   = module.platform.aws_s3_bucket_ownership_controls.logs
}

moved {
  from = aws_s3_bucket_server_side_encryption_configuration.logs
  to   = module.platform.aws_s3_bucket_server_side_encryption_configuration.logs
}

moved {
  from = aws_s3_bucket_lifecycle_configuration.logs
  to   = module.platform.aws_s3_bucket_lifecycle_configuration.logs
}

moved {
  from = aws_s3_bucket_policy.logs
  to   = module.platform.aws_s3_bucket_policy.logs
}

moved {
  from = aws_flow_log.vpc
  to   = module.platform.aws_flow_log.vpc
}

moved {
  from = helm_release.argocd
  to   = module.platform.helm_release.argocd
}

moved {
  from = helm_release.argocd_root
  to   = module.platform.helm_release.argocd_root
}
