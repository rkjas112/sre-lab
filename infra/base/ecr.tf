resource "aws_ecr_repository" "svc" {
  for_each             = toset(var.ecr_repos)
  name                 = "sre-lab/${each.key}"
  image_tag_mutability = "IMMUTABLE" # a tag always means the same image; deploys pin digests anyway

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "svc" {
  for_each   = aws_ecr_repository.svc
  repository = each.value.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 15 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 15 }
      action       = { type = "expire" }
    }]
  })
}
