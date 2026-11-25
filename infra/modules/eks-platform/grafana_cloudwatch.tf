# Layer 4 of observability: AWS's own metrics (CloudFront, ALB, NAT gateway, EBS) in Grafana through a
# CloudWatch data source. Read-only, through Pod Identity on Grafana's service account; no keys.
# Production: the same role in each account, or CloudWatch cross-account observability (OAM) into one
# monitoring account that Grafana reads.
module "grafana_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.11.0"

  name                 = "${var.name}-grafana-cloudwatch"
  attach_custom_policy = true
  policy_statements = [
    {
      sid = "CloudWatchRead"
      actions = [
        "cloudwatch:DescribeAlarmsForMetric", "cloudwatch:DescribeAlarmHistory", "cloudwatch:DescribeAlarms",
        "cloudwatch:ListMetrics", "cloudwatch:GetMetricData", "cloudwatch:GetInsightRuleReport",
        "logs:DescribeLogGroups", "logs:GetLogGroupFields", "logs:StartQuery", "logs:StopQuery",
        "logs:GetQueryResults", "logs:GetLogEvents",
        "ec2:DescribeTags", "ec2:DescribeInstances", "ec2:DescribeRegions", "tag:GetResources",
      ]
      resources = ["*"] # these read APIs don't support resource-level permissions
    }
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "observability"
      service_account = "grafana"
    }
  }
}
