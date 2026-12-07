output "db_instance_arn" {
  description = "ARN of the RDS instance (used as the source for cross-region snapshot copies or replicas)."
  value       = aws_db_instance.this.arn
}

output "endpoint" {
  description = "Connection endpoint of the RDS instance in address:port form."
  value       = aws_db_instance.this.endpoint
}

output "address" {
  description = "Hostname of the RDS instance, without the port."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Port the RDS instance listens on."
  value       = aws_db_instance.this.port
}

output "identifier" {
  description = "Identifier of the RDS instance."
  value       = aws_db_instance.this.identifier
}

output "security_group_id" {
  description = "ID of the security group attached to the RDS instance."
  value       = aws_security_group.this.id
}

output "db_subnet_group_name" {
  description = "Name of the DB subnet group."
  value       = aws_db_subnet_group.this.name
}

output "db_parameter_group_name" {
  description = "Name of the DB parameter group."
  value       = aws_db_parameter_group.this.name
}

output "master_user_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the RDS-managed master user credentials."
  value       = try(aws_db_instance.this.master_user_secret[0].secret_arn, null)
}
