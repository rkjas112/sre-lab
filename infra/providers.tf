provider "aws" {
  region = var.region

  default_tags {
    tags = {
      project = "sre-lab"
      owner   = "rohit"
    }
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)
}
