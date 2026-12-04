output "vault_arn" {
  description = "ARN of the primary AWS Backup vault."
  value       = aws_backup_vault.this.arn
}

output "plan_id" {
  description = "ID of the AWS Backup plan."
  value       = aws_backup_plan.this.id
}

output "role_arn" {
  description = "ARN of the IAM role AWS Backup assumes for backup and restore jobs."
  value       = aws_iam_role.backup.arn
}
