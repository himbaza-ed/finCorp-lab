variable "vault_name" {
  description = "Name of the primary AWS Backup vault created in the provider's region."
  type        = string
  default     = "fincorp-primary-vault"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{2,50}$", var.vault_name))
    error_message = "vault_name must be 2-50 characters of letters, numbers, hyphens or underscores."
  }
}

variable "kms_key_arn" {
  description = "ARN of a customer managed KMS key used to encrypt the vault. Leave null to use the AWS managed aws/backup key."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-zA-Z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", var.kms_key_arn))
    error_message = "kms_key_arn must be null or a valid KMS key ARN (arn:aws:kms:<region>:<account>:key/<id>)."
  }
}

variable "vault_force_destroy" {
  description = "Allow the vault to be destroyed even when it still holds recovery points. Keep false outside of throwaway lab environments."
  type        = bool
  default     = false
}

variable "plan_name" {
  description = "Name of the AWS Backup plan."
  type        = string
  default     = "fincorp-daily-dr-plan"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_.-]{1,50}$", var.plan_name))
    error_message = "plan_name must be 1-50 characters of letters, numbers, hyphens, underscores or periods."
  }
}

variable "rule_name" {
  description = "Name of the daily backup rule inside the plan."
  type        = string
  default     = "daily-with-cross-region-copy"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_.-]{1,50}$", var.rule_name))
    error_message = "rule_name must be 1-50 characters of letters, numbers, hyphens, underscores or periods."
  }
}

variable "schedule" {
  description = "AWS Backup schedule expression for the daily rule, in UTC."
  type        = string
  default     = "cron(0 3 * * ? *)"

  validation {
    condition     = can(regex("^(cron|rate)\\(.+\\)$", var.schedule))
    error_message = "schedule must be a cron(...) or rate(...) expression."
  }
}

variable "start_window_minutes" {
  description = "Minutes after the scheduled time within which a backup job must start before it is cancelled."
  type        = number
  default     = 60

  validation {
    condition     = var.start_window_minutes >= 60
    error_message = "start_window_minutes must be at least 60."
  }
}

variable "completion_window_minutes" {
  description = "Minutes after a backup job starts within which it must complete before it is cancelled. AWS requires at least start_window_minutes + 60."
  type        = number
  default     = 180

  validation {
    condition     = var.completion_window_minutes >= 120
    error_message = "completion_window_minutes must be at least 120."
  }
}

variable "retention_days" {
  description = "Number of days recovery points are kept in the primary vault before deletion."
  type        = number
  default     = 35

  validation {
    condition     = var.retention_days >= 1 && floor(var.retention_days) == var.retention_days
    error_message = "retention_days must be a whole number of at least 1."
  }
}

variable "destination_vault_arn" {
  description = "ARN of the DR backup vault in another region (created outside this module) that receives a copy of every recovery point."
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:backup:[a-z0-9-]+:[0-9]{12}:backup-vault:.+$", var.destination_vault_arn))
    error_message = "destination_vault_arn must be a backup vault ARN (arn:aws:backup:<region>:<account>:backup-vault:<name>)."
  }
}

variable "copy_retention_days" {
  description = "Number of days copied recovery points are kept in the destination (DR) vault before deletion."
  type        = number
  default     = 35

  validation {
    condition     = var.copy_retention_days >= 1 && floor(var.copy_retention_days) == var.copy_retention_days
    error_message = "copy_retention_days must be a whole number of at least 1."
  }
}

variable "role_name" {
  description = "Name of the IAM role AWS Backup assumes to create and restore recovery points."
  type        = string
  default     = "fincorp-aws-backup-role"

  validation {
    condition     = length(var.role_name) >= 1 && length(var.role_name) <= 64
    error_message = "role_name must be between 1 and 64 characters."
  }
}

variable "selection_name" {
  description = "Name of the backup selection that assigns tagged resources to the plan."
  type        = string
  default     = "fincorp-tagged-resources"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_.-]{1,50}$", var.selection_name))
    error_message = "selection_name must be 1-50 characters of letters, numbers, hyphens, underscores or periods."
  }
}

variable "selection_tag_key" {
  description = "Tag key that marks a resource for backup by this plan."
  type        = string
  default     = "Backup"

  validation {
    condition     = length(trimspace(var.selection_tag_key)) > 0
    error_message = "selection_tag_key must not be empty."
  }
}

variable "selection_tag_value" {
  description = "Tag value (matched with STRINGEQUALS) that marks a resource for backup by this plan."
  type        = string
  default     = "daily-dr"

  validation {
    condition     = length(trimspace(var.selection_tag_value)) > 0
    error_message = "selection_tag_value must not be empty."
  }
}

variable "tags" {
  description = "Tags applied to every taggable resource in this module, and to the recovery points the plan creates."
  type        = map(string)
  default     = {}
}
