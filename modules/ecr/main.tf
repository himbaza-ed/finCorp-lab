terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

locals {
  encryption_type = var.kms_key_arn == null ? "AES256" : "KMS"

  untagged_expiry_rule = {
    rulePriority = 1
    description  = "Expire untagged images older than ${var.untagged_image_expiry_days} days"
    selection = {
      tagStatus   = "untagged"
      countType   = "sinceImagePushed"
      countUnit   = "days"
      countNumber = var.untagged_image_expiry_days
    }
    action = {
      type = "expire"
    }
  }

  tagged_retention_rule = {
    rulePriority = 2
    description  = "Keep only the last ${coalesce(var.max_tagged_image_count, 1)} tagged images"
    selection = {
      tagStatus      = "tagged"
      tagPatternList = ["*"]
      countType      = "imageCountMoreThan"
      countNumber    = coalesce(var.max_tagged_image_count, 1)
    }
    action = {
      type = "expire"
    }
  }

  lifecycle_rules = concat(
    [local.untagged_expiry_rule],
    var.max_tagged_image_count == null ? [] : [local.tagged_retention_rule],
  )
}

resource "aws_ecr_repository" "this" {
  name                 = var.repository_name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = var.force_delete

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = local.encryption_type
    kms_key         = var.kms_key_arn
  }

  tags = var.tags
}

resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    rules = local.lifecycle_rules
  })
}
