################################################################################
# General
################################################################################

variable "identifier" {
  description = "Identifier of the RDS instance; also used as the name prefix for the subnet group, security group and parameter group."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,62}$", var.identifier)) && !can(regex("--|-$", var.identifier))
    error_message = "identifier must start with a lowercase letter, contain only lowercase letters, digits and hyphens, be at most 63 characters, and must not end with a hyphen or contain two consecutive hyphens."
  }
}

variable "tags" {
  description = "Tags applied to every taggable resource in this module (merged with the provider's default_tags)."
  type        = map(string)
  default     = {}
}

################################################################################
# Networking
################################################################################

variable "vpc_id" {
  description = "ID of the VPC in which the database security group is created."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnet IDs for the DB subnet group. Provide subnets in at least two Availability Zones."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "subnet_ids must contain at least two subnets (in different Availability Zones)."
  }
}

variable "port" {
  description = "Port the database listens on; the only port opened in the security group."
  type        = number
  default     = 5432

  validation {
    condition     = var.port >= 1150 && var.port <= 65535
    error_message = "port must be between 1150 and 65535."
  }
}

variable "allowed_cidr_blocks" {
  description = "IPv4 CIDR blocks allowed to connect on the DB port. 0.0.0.0/0 is rejected."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : can(cidrhost(c, 0))])
    error_message = "Every entry in allowed_cidr_blocks must be a valid IPv4 CIDR block."
  }

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : !endswith(c, "/0")])
    error_message = "allowed_cidr_blocks must not contain 0.0.0.0/0 (or any /0); restrict access to known networks."
  }
}

variable "allowed_security_group_ids" {
  description = "Security group IDs allowed to connect on the DB port (e.g. application or bastion security groups)."
  type        = list(string)
  default     = []
}

################################################################################
# Parameter group
################################################################################

variable "family" {
  description = "DB parameter group family, matching the engine and major version (e.g. postgres16)."
  type        = string
  default     = "postgres16"
}

variable "parameters" {
  description = "Optional list of DB parameters to set in the parameter group. apply_method is \"immediate\" (default) or \"pending-reboot\"."
  type = list(object({
    name         = string
    value        = string
    apply_method = optional(string, "immediate")
  }))
  default = []

  validation {
    condition     = alltrue([for p in var.parameters : contains(["immediate", "pending-reboot"], p.apply_method)])
    error_message = "Each parameter's apply_method must be \"immediate\" or \"pending-reboot\"."
  }
}

################################################################################
# Engine and sizing
################################################################################

variable "engine" {
  description = "Database engine (e.g. postgres, mysql)."
  type        = string
  default     = "postgres"
}

variable "engine_version" {
  description = "Engine version. A major version (e.g. \"16\") lets RDS pick the latest minor version."
  type        = string
  default     = "16"
}

variable "instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t3.micro"

  validation {
    condition     = startswith(var.instance_class, "db.")
    error_message = "instance_class must be a valid RDS instance class starting with \"db.\"."
  }
}

variable "allocated_storage" {
  description = "Initial allocated storage in GiB."
  type        = number
  default     = 20

  validation {
    condition     = var.allocated_storage >= 20 && var.allocated_storage <= 65536
    error_message = "allocated_storage must be between 20 and 65536 GiB."
  }
}

variable "max_allocated_storage" {
  description = "Upper limit in GiB for storage autoscaling. null disables autoscaling."
  type        = number
  default     = null
}

variable "storage_type" {
  description = "Storage type: gp2, gp3, io1 or io2."
  type        = string
  default     = "gp3"

  validation {
    condition     = contains(["gp2", "gp3", "io1", "io2"], var.storage_type)
    error_message = "storage_type must be one of gp2, gp3, io1, io2."
  }
}

################################################################################
# Database and credentials
################################################################################

variable "db_name" {
  description = "Name of the initial database created on the instance. null creates no database."
  type        = string
  default     = "fincorp"
}

variable "username" {
  description = "Master username. The password is generated and stored by RDS in Secrets Manager (manage_master_user_password = true); no password is ever passed to this module."
  type        = string
  default     = "fincorp_admin"

  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9_]{0,62}$", var.username)) && !contains(["admin", "postgres", "rdsadmin"], lower(var.username))
    error_message = "username must start with a letter, contain only letters, digits and underscores, be at most 63 characters, and must not be a reserved name (admin, postgres, rdsadmin)."
  }
}

################################################################################
# Encryption
################################################################################

variable "kms_key_id" {
  description = "ARN of a customer managed KMS key for storage encryption. null uses the AWS managed aws/rds key. Storage encryption is always on."
  type        = string
  default     = null
}

variable "master_user_secret_kms_key_id" {
  description = "KMS key ARN, ID or alias used to encrypt the master user secret in Secrets Manager. null uses the aws/secretsmanager key."
  type        = string
  default     = null
}

################################################################################
# Availability, backup and maintenance
################################################################################

variable "multi_az" {
  description = "Whether to deploy a synchronous standby in a second Availability Zone."
  type        = bool
  default     = true
}

variable "backup_retention_period" {
  description = "Days to retain automated backups (1-35). At least 1 is required for point-in-time recovery and cross-region backup replication."
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_period >= 1 && var.backup_retention_period <= 35 && floor(var.backup_retention_period) == var.backup_retention_period
    error_message = "backup_retention_period must be a whole number between 1 and 35."
  }
}

variable "backup_window" {
  description = "Daily UTC window for automated backups (hh24:mi-hh24:mi). Must not overlap maintenance_window. null lets AWS choose."
  type        = string
  default     = null
}

variable "maintenance_window" {
  description = "Weekly UTC maintenance window (ddd:hh24:mi-ddd:hh24:mi). null lets AWS choose."
  type        = string
  default     = null
}

variable "auto_minor_version_upgrade" {
  description = "Whether minor engine upgrades are applied automatically during the maintenance window."
  type        = bool
  default     = true
}

variable "apply_immediately" {
  description = "Whether modifications are applied immediately instead of during the next maintenance window."
  type        = bool
  default     = false
}

################################################################################
# Deletion safeguards
################################################################################

variable "deletion_protection" {
  description = "Whether deletion protection is enabled. Must be set to false (and applied) before the instance can be destroyed."
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "Whether to skip the final snapshot on deletion. Keep false for production data."
  type        = bool
  default     = false
}

variable "final_snapshot_identifier" {
  description = "Name of the final snapshot taken on deletion. null defaults to \"<identifier>-final\". Ignored when skip_final_snapshot is true."
  type        = string
  default     = null
}
