variable "name" {
  description = "Prefix for the DB subnet group and security group names."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,40}$", var.name))
    error_message = "name must be 2-41 characters of lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "vault_name" {
  description = "Name of the destination backup vault in the DR region."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{2,50}$", var.vault_name))
    error_message = "vault_name must be 2-50 characters of letters, numbers, hyphens or underscores."
  }
}

variable "kms_key_arn" {
  description = "ARN of a customer managed KMS key in the DR region to encrypt copied recovery points. Null uses the AWS managed key for AWS Backup."
  type        = string
  default     = null
}

variable "vault_force_destroy" {
  description = "Allow terraform destroy to delete the vault while it still holds recovery points. Leave false: these are the DR copies."
  type        = bool
  default     = false
}

variable "vpc_id" {
  description = "ID of the DR-region VPC the restored database is placed in."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnet IDs in the DR region for the restore DB subnet group, in at least two availability zones."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "subnet_ids must contain at least two subnets (in different availability zones)."
  }
}

variable "db_port" {
  description = "Port the restored database listens on (match the primary's port)."
  type        = number
  default     = 5432

  validation {
    condition     = var.db_port >= 1150 && var.db_port <= 65535
    error_message = "db_port must be between 1150 and 65535 (the range RDS allows)."
  }
}

variable "allowed_cidr_blocks" {
  description = "IPv4 CIDR blocks allowed to reach the restored database on db_port. Any /0 is rejected."
  type        = list(string)

  validation {
    condition     = length(var.allowed_cidr_blocks) > 0
    error_message = "allowed_cidr_blocks must not be empty, otherwise the restored database is unreachable."
  }

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : can(cidrhost(c, 0))])
    error_message = "Every entry in allowed_cidr_blocks must be a valid IPv4 CIDR block."
  }

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : !endswith(c, "/0")])
    error_message = "allowed_cidr_blocks must not contain 0.0.0.0/0 (or any /0)."
  }
}

variable "tags" {
  description = "Tags applied to every taggable resource in this module, in addition to the provider's default_tags."
  type        = map(string)
  default     = {}
}
