locals {
  name = var.project_name

  # AWS Backup selects resources by this tag. The value carries the project
  # name so the plan cannot pick up other teams' resources in the shared account.
  backup_tag_key   = "Backup"
  backup_tag_value = "${var.project_name}-daily-dr"

  # Parameter group family follows the engine's major version, e.g. 16 -> postgres16.
  rds_family = "postgres${split(".", var.rds_engine_version)[0]}"
}

# Cross-variable validation needs Terraform 1.9 and this repo allows 1.5, so a
# check block warns at plan time instead. A DR copy into the same region is no DR.
check "dr_region_differs_from_primary" {
  assert {
    condition     = var.dr_region != var.primary_region
    error_message = "dr_region (${var.dr_region}) must differ from primary_region (${var.primary_region}); the brief requires a cross-region copy and restore."
  }
}

################################################################################
# Primary region
################################################################################

module "vpc" {
  source = "./modules/vpc"

  name       = "${local.name}-primary"
  cidr_block = var.primary_vpc_cidr
}

module "ecr" {
  source = "./modules/ecr"

  repository_name = "${local.name}-app"
}

module "codeartifact" {
  source = "./modules/codeartifact"

  domain_name     = local.name
  repository_name = local.name
}

module "rds" {
  source = "./modules/rds"

  identifier = "${local.name}-primary"

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnet_ids

  # Only clients inside the VPC may connect; nothing outside it can route in.
  allowed_cidr_blocks = [module.vpc.vpc_cidr_block]

  engine_version          = var.rds_engine_version
  family                  = local.rds_family
  instance_class          = var.rds_instance_class
  allocated_storage       = var.rds_allocated_storage
  multi_az                = var.rds_multi_az
  deletion_protection     = var.rds_deletion_protection
  backup_retention_period = var.rds_backup_retention_period

  # Marks the database for the AWS Backup plan below.
  tags = {
    (local.backup_tag_key) = local.backup_tag_value
  }
}

# CodeBuild runs outside the VPC (the pipeline module sets no vpc_config), so
# the VPC needs no NAT gateway for builds to reach GitHub, CodeArtifact and ECR.
module "pipeline" {
  source = "./modules/pipeline"

  name              = local.name
  source_repository = var.pipeline_source_repository
  source_branch     = var.pipeline_source_branch

  ecr_repository_url = module.ecr.repository_url
  ecr_repository_arn = module.ecr.repository_arn

  codeartifact_domain_name     = module.codeartifact.domain_name
  codeartifact_domain_owner    = module.codeartifact.domain_owner
  codeartifact_domain_arn      = module.codeartifact.domain_arn
  codeartifact_repository_name = module.codeartifact.repository_name
  codeartifact_repository_arn  = module.codeartifact.repository_arn
}

module "backup_dr" {
  source = "./modules/backup-dr"

  vault_name     = "${local.name}-primary-vault"
  plan_name      = "${local.name}-daily-dr"
  role_name      = "${local.name}-aws-backup"
  selection_name = "${local.name}-tagged-resources"

  schedule            = var.backup_schedule
  retention_days      = var.backup_retention_days
  copy_retention_days = var.backup_copy_retention_days

  selection_tag_key   = local.backup_tag_key
  selection_tag_value = local.backup_tag_value

  # Every daily recovery point is copied to the vault in the DR region.
  destination_vault_arn = module.dr_target.vault_arn

  # Recovery points are created by AWS Backup, not Terraform, so default_tags
  # never reach them. The module sets these as recovery_point_tags so every
  # backup can be attributed and cleaned up by tag in the shared account.
  tags = {
    Project    = var.project_name
    CostCenter = var.cost_center
  }
}

################################################################################
# DR region
#
# Built ahead of time so a restore has a VPC, subnet group and security group
# waiting, keeping the drill inside the brief's 30-minute target.
################################################################################

module "vpc_dr" {
  source = "./modules/vpc"

  providers = {
    aws = aws.dr
  }

  name       = "${local.name}-dr"
  cidr_block = var.dr_vpc_cidr
}

module "dr_target" {
  source = "./modules/dr-target"

  providers = {
    aws = aws.dr
  }

  name       = "${local.name}-dr"
  vault_name = "${local.name}-dr-vault"

  vpc_id              = module.vpc_dr.vpc_id
  subnet_ids          = module.vpc_dr.private_subnet_ids
  db_port             = module.rds.port
  allowed_cidr_blocks = [module.vpc_dr.vpc_cidr_block]
}
