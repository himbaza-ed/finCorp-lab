terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

data "aws_partition" "current" {}

# -----------------------------------------------------------------------------
# Primary backup vault (in the provider's region)
# -----------------------------------------------------------------------------
resource "aws_backup_vault" "this" {
  name          = var.vault_name
  kms_key_arn   = var.kms_key_arn
  force_destroy = var.vault_force_destroy

  tags = var.tags
}

# -----------------------------------------------------------------------------
# Backup plan: daily rule with a cross-region copy to the DR vault
# -----------------------------------------------------------------------------
resource "aws_backup_plan" "this" {
  name = var.plan_name

  rule {
    rule_name                = var.rule_name
    target_vault_name        = aws_backup_vault.this.name
    schedule                 = var.schedule
    start_window             = var.start_window_minutes
    completion_window        = var.completion_window_minutes
    enable_continuous_backup = false
    recovery_point_tags      = var.tags

    lifecycle {
      delete_after = var.retention_days
    }

    copy_action {
      destination_vault_arn = var.destination_vault_arn

      lifecycle {
        delete_after = var.copy_retention_days
      }
    }
  }

  tags = var.tags
}

# -----------------------------------------------------------------------------
# IAM role assumed by AWS Backup to create and restore recovery points
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "backup_assume_role" {
  statement {
    sid     = "AllowAWSBackupAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = var.role_name
  description        = "Service role used by AWS Backup for plan ${var.plan_name}."
  assume_role_policy = data.aws_iam_policy_document.backup_assume_role.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restores" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

# -----------------------------------------------------------------------------
# Resource selection: every resource carrying the configured tag
# -----------------------------------------------------------------------------
resource "aws_backup_selection" "this" {
  name         = var.selection_name
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = var.selection_tag_key
    value = var.selection_tag_value
  }

  # The role must hold its managed policies before AWS Backup validates it.
  depends_on = [
    aws_iam_role_policy_attachment.backup,
    aws_iam_role_policy_attachment.restores,
  ]
}
