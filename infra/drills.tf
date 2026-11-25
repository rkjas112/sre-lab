# Drill S7 ("pods get nodes but cannot get IP addresses"): a deliberately tiny subnet. A /28 has 16 addresses,
# AWS keeps 5, and with VPC CNI prefix delegation every node needs whole free /28 blocks for its pods, so a node
# launched here gets its own IP but can never get a prefix for pods. Only the drill NodePool (taint drill=ip)
# may use it; it carries no discovery or load balancer tags, so nothing else lands here.
# Remove this file after the drill (the subnet is free; the drill node is not).
resource "aws_subnet" "drill_tiny" {
  vpc_id            = module.platform.vpc_id
  cidr_block        = "10.0.250.0/28"
  availability_zone = module.platform.azs[0]
  tags = {
    Name  = "${var.name}-drill-tiny"
    drill = "ip-exhaustion"
  }
}

resource "aws_route_table_association" "drill_tiny" {
  subnet_id      = aws_subnet.drill_tiny.id
  route_table_id = module.platform.private_route_table_ids[0] # same NAT route as the real private subnets
}
