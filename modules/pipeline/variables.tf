variable "name" {
  description = "Name of the pipeline. Also used for the CodeBuild project, IAM roles, log group, GitHub connection and as the artifact bucket prefix."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,23}$", var.name))
    error_message = "name must be 2-24 characters of lowercase letters, digits and hyphens, starting with a letter (keeps the connection name within its 32-character limit and the bucket prefix valid)."
  }
}

variable "source_repository" {
  description = "GitHub repository the pipeline builds, as <owner>/<repo>."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.source_repository))
    error_message = "source_repository must be in the form <owner>/<repo>."
  }
}

variable "source_branch" {
  description = "Branch whose pushes trigger the pipeline."
  type        = string
  default     = "main"
}

variable "app_path" {
  description = "Directory in the source repository holding the Dockerfile and build context."
  type        = string
  default     = "app"
}

variable "ecr_repository_url" {
  description = "URL of the ECR repository images are pushed to (the ecr module's repository_url)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com(\\.cn)?/.+$", var.ecr_repository_url))
    error_message = "ecr_repository_url must look like <account>.dkr.ecr.<region>.amazonaws.com/<name>."
  }
}

variable "ecr_repository_arn" {
  description = "ARN of the ECR repository (the ecr module's repository_arn). The build role may push only to this repository."
  type        = string
}

variable "codeartifact_domain_name" {
  description = "CodeArtifact domain the build resolves dependencies from (the codeartifact module's domain_name)."
  type        = string
}

variable "codeartifact_domain_owner" {
  description = "Account ID that owns the CodeArtifact domain (the codeartifact module's domain_owner)."
  type        = string
}

variable "codeartifact_domain_arn" {
  description = "ARN of the CodeArtifact domain (the codeartifact module's domain_arn)."
  type        = string
}

variable "codeartifact_repository_name" {
  description = "CodeArtifact repository the build reads from (the codeartifact module's repository_name)."
  type        = string
}

variable "codeartifact_repository_arn" {
  description = "ARN of the CodeArtifact repository (the codeartifact module's repository_arn)."
  type        = string
}

variable "trivy_version" {
  description = "Trivy release used for the pre-push vulnerability gate. The download is checked against the release's published checksums."
  type        = string
  default     = "0.56.2"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.trivy_version))
    error_message = "trivy_version must be a plain version such as 0.56.2 (no leading v)."
  }
}

variable "build_compute_type" {
  description = "CodeBuild compute type."
  type        = string
  default     = "BUILD_GENERAL1_SMALL"
}

variable "build_timeout_minutes" {
  description = "Minutes before CodeBuild stops a build."
  type        = number
  default     = 30

  validation {
    condition     = var.build_timeout_minutes >= 5 && var.build_timeout_minutes <= 480
    error_message = "build_timeout_minutes must be between 5 and 480."
  }
}

variable "log_retention_days" {
  description = "Days to keep CodeBuild logs in CloudWatch."
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a retention period CloudWatch Logs accepts (e.g. 7, 14, 30, 90, 365)."
  }
}

variable "artifact_retention_days" {
  description = "Days to keep pipeline artifacts (and their old versions) in the artifact bucket."
  type        = number
  default     = 30

  validation {
    condition     = var.artifact_retention_days >= 1
    error_message = "artifact_retention_days must be at least 1."
  }
}

variable "artifact_bucket_force_destroy" {
  description = "Allow terraform destroy to delete the artifact bucket while it still holds objects."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to every taggable resource in this module, in addition to the provider's default_tags."
  type        = map(string)
  default     = {}
}
