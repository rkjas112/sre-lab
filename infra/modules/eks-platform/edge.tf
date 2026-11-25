# Production-style edge:  viewer --HTTPS--> CloudFront + WAF --(VPC origin, private)--> internal ALB --> Envoy pods
# The ALB is internal: it has no public IP and no route from the internet. CloudFront reaches it through a
# CloudFront VPC origin (CloudFront-managed ENIs inside our private subnets), so WAF can't be bypassed.
# The ALB security group admits only CloudFront's VPC-origin security group; the listener still answers 403
# without CloudFront's secret header (defence in depth).
# Trade-off (no domain): no public certificate, so the CloudFront->ALB hop is HTTP, but now entirely inside the VPC.
# Production: ACM certificate on the ALB and HTTPS on that hop too.
resource "random_password" "origin_secret" {
  length  = 40
  special = false
}

resource "aws_security_group" "alb" {
  name_prefix = "${var.name}-alb-"
  description = "Internal ALB, reachable only from CloudFront VPC origins"
  vpc_id      = module.vpc.vpc_id
  tags        = { Name = "${var.name}-alb" }

  # Other groups' rules reference this one, so a replacement must create the new group and repoint those
  # rules before deleting the old group (the default order fails with DependencyViolation).
  lifecycle {
    create_before_destroy = true
  }
}

# CloudFront creates this security group in our VPC for its VPC-origin ENIs; only it may reach the ALB.
data "aws_security_group" "cloudfront_vpc_origins" {
  vpc_id = module.vpc.vpc_id
  filter {
    name   = "group-name"
    values = ["CloudFront-VPCOrigins-Service-SG"]
  }
  depends_on = [aws_cloudfront_vpc_origin.alb]
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_cloudfront" {
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP from CloudFront VPC origin ENIs only"
  referenced_security_group_id = data.aws_security_group.cloudfront_vpc_origins.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_pods" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To Envoy frontend-proxy pods (IP targets)"
  referenced_security_group_id = module.eks.node_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_ingress_rule" "pods_from_alb" {
  security_group_id            = module.eks.node_security_group_id
  description                  = "ALB to frontend-proxy pods"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_lb" "public" {
  name                       = var.name
  load_balancer_type         = "application"
  internal                   = true
  subnets                    = module.vpc.private_subnets
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true
  idle_timeout               = 60

  access_logs {
    bucket  = aws_s3_bucket.logs.id
    prefix  = "alb"
    enabled = true
  }
  depends_on = [aws_s3_bucket_policy.logs]
}

resource "aws_cloudfront_vpc_origin" "alb" {
  vpc_origin_endpoint_config {
    name                   = "${var.name}-alb"
    arn                    = aws_lb.public.arn
    http_port              = 80
    https_port             = 443
    origin_protocol_policy = "http-only"
    origin_ssl_protocols {
      items    = ["TLSv1.2"]
      quantity = 1
    }
  }
}

# Pods are registered by the Load Balancer Controller through a TargetGroupBinding (gitops/shop).
resource "aws_lb_target_group" "frontend" {
  name                 = "${var.name}-frontend"
  vpc_id               = module.vpc.vpc_id
  target_type          = "ip"
  protocol             = "HTTP"
  port                 = 8080
  deregistration_delay = 30

  health_check {
    path                = "/"
    matcher             = "200-399"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.public.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }
}

resource "aws_lb_listener_rule" "from_cloudfront" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 1

  condition {
    http_header {
      http_header_name = "X-Origin-Verify"
      values           = [random_password.origin_secret.result]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.frontend.arn
  }
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewer"
}

resource "aws_cloudfront_distribution" "shop" {
  enabled         = true
  comment         = "${var.name} shop"
  http_version    = "http2and3"
  is_ipv6_enabled = true
  price_class     = "PriceClass_200"
  web_acl_id      = aws_wafv2_web_acl.edge.arn

  origin {
    origin_id   = "alb"
    domain_name = aws_lb.public.dns_name

    vpc_origin_config {
      vpc_origin_id       = aws_cloudfront_vpc_origin.alb.id
      origin_read_timeout = 30
    }

    custom_header {
      name  = "X-Origin-Verify"
      value = random_password.origin_secret.result
    }
  }

  # Dynamic shop pages: no caching, pass everything through.
  default_cache_behavior {
    target_origin_id         = "alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id
  }

  # Next.js static assets are content-hashed: cache them at the edge.
  ordered_cache_behavior {
    path_pattern           = "/_next/static/*"
    target_origin_id       = "alb"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = data.aws_cloudfront_cache_policy.optimized.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}
