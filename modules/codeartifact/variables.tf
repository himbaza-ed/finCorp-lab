variable "domain_name" {
  description = "Name of the CodeArtifact domain. Lowercase letters, digits and hyphens; must start with a letter."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,49}$", var.domain_name))
    error_message = "domain_name must be 2-50 characters of lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "repository_name" {
  description = "Name of the repository builds consume. The npm and PyPI proxy repositories are named <repository_name>-npm-store and <repository_name>-pypi-store."
  type        = string
  default     = "fincorp"

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{1,88}$", var.repository_name))
    error_message = "repository_name must be 2-89 characters of letters, digits, '.', '_' or '-', starting with a letter or digit (the -pypi-store suffix must still fit in 100 characters)."
  }
}

variable "kms_key_arn" {
  description = "ARN of a customer managed KMS key to encrypt the domain's assets. Null uses the AWS managed key for CodeArtifact."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags applied to every taggable resource in this module, in addition to the provider's default_tags."
  type        = map(string)
  default     = {}
}
