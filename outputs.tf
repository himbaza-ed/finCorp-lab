################################################################################
# Artifact pipeline
################################################################################

output "ecr_repository_url" {
  description = "ECR repository the pipeline pushes images to."
  value       = module.ecr.repository_url
}

output "codeartifact_pypi_endpoint" {
  description = "CodeArtifact PyPI endpoint builds resolve dependencies from."
  value       = module.codeartifact.pypi_endpoint
}

output "codeartifact_npm_endpoint" {
  description = "CodeArtifact npm endpoint builds resolve dependencies from."
  value       = module.codeartifact.npm_endpoint
}

output "pipeline_name" {
  description = "Name of the CodePipeline pipeline."
  value       = module.pipeline.pipeline_name
}

output "github_connection_arn" {
  description = "GitHub connection to activate once in the console before the pipeline can run."
  value       = module.pipeline.github_connection_arn
}

################################################################################
# Primary database and backups
################################################################################

output "project_name" {
  description = "Project name, the value of every resource's Project tag; the DR runbook's delete guards compare against it."
  value       = var.project_name
}

output "primary_region" {
  description = "Region of the primary database, pipeline and backup plan."
  value       = var.primary_region
}

output "rds_identifier" {
  description = "Identifier of the primary database."
  value       = module.rds.identifier
}

output "rds_instance_arn" {
  description = "ARN of the primary database; the DR drill backs it up and finds its copied recovery points by this ARN."
  value       = module.rds.db_instance_arn
}

output "rds_endpoint" {
  description = "Endpoint of the primary database (reachable only from inside the primary VPC)."
  value       = module.rds.endpoint
}

output "rds_master_user_secret_arn" {
  description = "Secrets Manager secret holding the primary database's master password."
  value       = module.rds.master_user_secret_arn
}

output "backup_primary_vault_arn" {
  description = "ARN of the primary-region backup vault, where the plan's recovery points land first."
  value       = module.backup_dr.vault_arn
}

output "backup_plan_id" {
  description = "ID of the daily AWS Backup plan."
  value       = module.backup_dr.plan_id
}

output "backup_role_arn" {
  description = "IAM role AWS Backup uses for backups and restores; pass it to the DR restore job."
  value       = module.backup_dr.role_arn
}

################################################################################
# DR region: what the drill needs
################################################################################

output "dr_region" {
  description = "Region the database is restored into."
  value       = var.dr_region
}

output "dr_backup_vault_arn" {
  description = "ARN of the DR-region vault that receives the cross-region copies."
  value       = module.dr_target.vault_arn
}

output "dr_backup_vault_name" {
  description = "DR-region vault holding the copied recovery points to restore from."
  value       = module.dr_target.vault_name
}

output "dr_db_subnet_group_name" {
  description = "DB subnet group to restore into in the DR region."
  value       = module.dr_target.db_subnet_group_name
}

output "dr_security_group_id" {
  description = "Security group to attach to the restored database in the DR region."
  value       = module.dr_target.security_group_id
}

output "dr_vpc_id" {
  description = "ID of the DR-region VPC."
  value       = module.vpc_dr.vpc_id
}
