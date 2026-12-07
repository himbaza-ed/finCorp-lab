output "domain_name" {
  description = "Name of the CodeArtifact domain."
  value       = aws_codeartifact_domain.this.domain
}

output "domain_owner" {
  description = "AWS account ID that owns the domain, needed by get-authorization-token and get-repository-endpoint."
  value       = aws_codeartifact_domain.this.owner
}

output "domain_arn" {
  description = "ARN of the domain, for IAM policies granting codeartifact:GetAuthorizationToken."
  value       = aws_codeartifact_domain.this.arn
}

output "repository_name" {
  description = "Name of the repository builds consume."
  value       = aws_codeartifact_repository.this.repository
}

output "repository_arn" {
  description = "ARN of the repository builds consume, for IAM policies granting read access."
  value       = aws_codeartifact_repository.this.arn
}

output "npm_endpoint" {
  description = "npm registry endpoint of the repository builds consume."
  value       = data.aws_codeartifact_repository_endpoint.npm.repository_endpoint
}

output "pypi_endpoint" {
  description = "PyPI endpoint of the repository builds consume (append 'simple/' for pip's index URL)."
  value       = data.aws_codeartifact_repository_endpoint.pypi.repository_endpoint
}
