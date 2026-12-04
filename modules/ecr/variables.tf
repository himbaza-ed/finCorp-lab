variable "repository_name" {
  description = "Name of the ECR repository. Lowercase letters, digits and the separators '.', '_', '-' and '/' only."
  type        = string

  validation {
    condition     = length(var.repository_name) >= 2 && length(var.repository_name) <= 256 && can(regex("^[a-z0-9]+([._-][a-z0-9]+)*(/[a-z0-9]+([._-][a-z0-9]+)*)*$", var.repository_name))
    error_message = "The repository_name must be 2-256 characters of lowercase letters, digits and the separators '.', '_', '-' or '/', starting and ending with a letter or digit."
  }
}

variable "force_delete" {
  description = "If true, the repository is deleted even if it still contains images. Keep false to protect released artifacts."
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "ARN of a customer-managed KMS key used to encrypt images. When null, AES256 (Amazon S3-managed keys) is used."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-zA-Z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", var.kms_key_arn))
    error_message = "The kms_key_arn must be null or a valid KMS key ARN (arn:aws:kms:<region>:<account-id>:key/<key-id>)."
  }
}

variable "untagged_image_expiry_days" {
  description = "Number of days after push after which untagged images are expired by the lifecycle policy."
  type        = number
  default     = 7

  validation {
    condition     = var.untagged_image_expiry_days >= 1 && floor(var.untagged_image_expiry_days) == var.untagged_image_expiry_days
    error_message = "The untagged_image_expiry_days must be a whole number greater than or equal to 1."
  }
}

variable "max_tagged_image_count" {
  description = "If set, keep only the most recent N tagged images and expire older ones. Null (default) keeps all tagged images."
  type        = number
  default     = null

  validation {
    condition     = var.max_tagged_image_count == null ? true : (var.max_tagged_image_count >= 1 && floor(var.max_tagged_image_count) == var.max_tagged_image_count)
    error_message = "The max_tagged_image_count must be null or a whole number greater than or equal to 1."
  }
}

variable "tags" {
  description = "Tags applied to every taggable resource in this module. Merged with the provider's default_tags."
  type        = map(string)
  default     = {}
}
