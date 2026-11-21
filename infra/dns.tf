# Private DNS: resolvable only inside the VPC. Used by the DNS drills (wrong record, missing VPC association, TTL).

resource "aws_route53_zone" "internal" {
  name          = "${var.name}.internal"
  comment       = "Private zone for ${var.name}"
  force_destroy = true

  vpc {
    vpc_id = module.vpc.vpc_id
  }
}

resource "aws_route53_record" "alb" {
  zone_id = aws_route53_zone.internal.zone_id
  name    = "alb.${aws_route53_zone.internal.name}"
  type    = "A"

  alias {
    name                   = aws_lb.public.dns_name
    zone_id                = aws_lb.public.zone_id
    evaluate_target_health = false
  }
}
