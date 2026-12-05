################################################################################
# Project and tagging
################################################################################

variable "project_name" {
  description = "Project name. Applied to every resource as the Project default tag, and used as the prefix for resource names."
  type        = string
  default     = "fincorp-lab"

  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,14}[a-z0-9])?$", var.project_name)) && !strcontains(var.project_name, "--")
    error_message = "project_name must be 1-16 characters of lowercase letters, digits and single hyphens, starting with a letter and not ending with a hyphen (it prefixes names with tight length limits)."
  }
}

variable "cost_center" {
  description = "Cost center, applied to every resource as the CostCenter default tag."
  type        = string

  validation {
    condition     = length(trimspace(var.cost_center)) > 0
    error_message = "cost_center must not be empty."
  }
}

################################################################################
# Regions (the brief fixes these: primary us-east-1, DR us-west-2)
################################################################################

variable "primary_region" {
  description = "Primary region: the live database, the artifact pipeline and the backup plan."
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "DR region: receives the cross-region backup copies and is where the database is restored. Must differ from primary_region."
  type        = string
  default     = "us-west-2"
}

################################################################################
# Networking
################################################################################

variable "primary_vpc_cidr" {
  description = "CIDR block of the primary-region VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "dr_vpc_cidr" {
  description = "CIDR block of the DR-region VPC. Kept distinct from primary_vpc_cidr so the two could be peered later."
  type        = string
  default     = "10.41.0.0/16"
}

################################################################################
# Artifact pipeline
################################################################################

variable "pipeline_source_repository" {
  description = "GitHub repository the pipeline builds, as <owner>/<repo>."
  type        = string
  default     = "himbaza-ed/finCorp-lab"
}

variable "pipeline_source_branch" {
  description = "Branch whose pushes trigger the pipeline."
  type        = string
  default     = "main"
}

################################################################################
# Primary database
################################################################################

variable "rds_engine_version" {
  description = "PostgreSQL major version (or major.minor) for the primary database. The parameter group family is derived from the major version."
  type        = string
  default     = "16"

  validation {
    condition     = can(regex("^[0-9]+(\\.[0-9]+)?$", var.rds_engine_version))
    error_message = "rds_engine_version must look like 16 or 16.4."
  }
}

variable "rds_instance_class" {
  description = "Instance class of the primary database."
  type        = string
  default     = "db.t3.micro"
}

variable "rds_allocated_storage" {
  description = "Allocated storage of the primary database, in GiB."
  type        = number
  default     = 20
}

variable "rds_multi_az" {
  description = "Run the primary database Multi-AZ. Off by default to keep a lab on a shared account cheap; the brief's DR is cross-region via AWS Backup, not Multi-AZ."
  type        = bool
  default     = false
}

variable "rds_deletion_protection" {
  description = "Deletion protection on the primary database. Keep true; set false deliberately, and only for the DR drill, which deletes the primary on purpose."
  type        = bool
  default     = true
}

variable "rds_backup_retention_period" {
  description = "Days of RDS automated backups (point-in-time recovery) on the primary database, separate from AWS Backup's daily copies."
  type        = number
  default     = 7
}

################################################################################
# AWS Backup
################################################################################

variable "backup_schedule" {
  description = "Schedule of the daily backup rule, as an AWS cron expression (UTC)."
  type        = string
  default     = "cron(0 3 * * ? *)"
}

variable "backup_retention_days" {
  description = "Days to keep recovery points in the primary-region vault."
  type        = number
  default     = 35
}

variable "backup_copy_retention_days" {
  description = "Days to keep the cross-region copies in the DR vault."
  type        = number
  default     = 35
}
