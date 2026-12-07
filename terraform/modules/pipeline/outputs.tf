output "pipeline_name" {
  description = "Name of the CodePipeline pipeline."
  value       = aws_codepipeline.this.name
}

output "pipeline_arn" {
  description = "ARN of the CodePipeline pipeline."
  value       = aws_codepipeline.this.arn
}

output "codebuild_project_name" {
  description = "Name of the CodeBuild project that builds, scans and pushes the image."
  value       = aws_codebuild_project.this.name
}

output "codebuild_role_arn" {
  description = "ARN of the CodeBuild service role."
  value       = aws_iam_role.codebuild.arn
}

output "github_connection_arn" {
  description = "ARN of the GitHub connection. It starts PENDING and must be activated once in the console."
  value       = aws_codestarconnections_connection.github.arn
}

output "github_connection_status" {
  description = "Status of the GitHub connection (PENDING until the console handshake is completed)."
  value       = aws_codestarconnections_connection.github.connection_status
}

output "artifact_bucket_name" {
  description = "Name of the S3 bucket holding pipeline artifacts."
  value       = aws_s3_bucket.artifacts.bucket
}

output "log_group_name" {
  description = "CloudWatch log group holding build logs, including both vulnerability gate results."
  value       = aws_cloudwatch_log_group.codebuild.name
}
