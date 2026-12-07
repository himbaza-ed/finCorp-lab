output "vault_arn" {
  description = "ARN of the destination backup vault; pass to the backup-dr module as destination_vault_arn."
  value       = aws_backup_vault.this.arn
}

output "vault_name" {
  description = "Name of the destination backup vault, where the DR drill finds the copied recovery points."
  value       = aws_backup_vault.this.name
}

output "db_subnet_group_name" {
  description = "DB subnet group to restore into (--db-subnet-group-name)."
  value       = aws_db_subnet_group.restore.name
}

output "security_group_id" {
  description = "Security group to attach to the restored database (--vpc-security-group-ids)."
  value       = aws_security_group.restore.id
}
