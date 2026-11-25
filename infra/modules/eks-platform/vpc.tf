module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.8.0"

  name = var.name
  cidr = var.vpc_cidr
  azs  = local.azs

  # /19 private subnets leave room for prefix delegation (each node takes /28 blocks).
  private_subnets = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 3, i)]       # one /19 per AZ: 10.0.0.0/19, 10.0.32.0/19, ...
  public_subnets  = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 8, 240 + i)] # one /24 per AZ: 10.0.240.0/24 ...

  enable_nat_gateway = true
  # single_nat_gateway = true: one NAT for all AZs (cheap; an AZ outage takes egress down). Prod: false = one NAT per AZ.
  single_nat_gateway     = var.single_nat_gateway
  one_nat_gateway_per_az = !var.single_nat_gateway

  enable_dns_hostnames = true
  enable_dns_support   = true

  public_subnet_tags = {
    "kubernetes.io/role/elb" = "1" # public subnets: NAT gateway only (the ALB is internal)
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = "1"
    "karpenter.sh/discovery"          = var.name # Karpenter launches nodes into these subnets
  }
}

# Free gateway endpoint: S3 traffic (ECR image layers, Loki/Tempo/Mimir) skips the NAT and its per-GB charge.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.vpc.private_route_table_ids

  tags = { Name = "${var.name}-s3" }
}
