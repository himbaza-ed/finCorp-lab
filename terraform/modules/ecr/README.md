# ECR module

Creates an Amazon ECR repository for FinCorp's immutable artifact pipeline.

- **Immutable tags**: `image_tag_mutability = "IMMUTABLE"`, so a released tag (for example `v1.4.2`) can never be overwritten.
- **Scan on push**: every pushed image is scanned for vulnerabilities.
- **Encryption at rest**: AES256 by default, or a customer-managed KMS key when `kms_key_arn` is set.
- **Lifecycle policy**: untagged images expire after `untagged_image_expiry_days` (default 7). Optionally, only the last `max_tagged_image_count` tagged images are kept.
- **Deletion protection**: `force_delete` defaults to `false`, so a repository that still holds images cannot be destroyed by accident.

The module has no provider block. It inherits the caller's AWS provider, including its `default_tags`.

## Usage

```hcl
module "ecr" {
  source = "./modules/ecr"

  repository_name            = "fincorp/payments-api"
  untagged_image_expiry_days = 7
  max_tagged_image_count     = 50

  # Optional: use a customer-managed KMS key instead of AES256
  # kms_key_arn = aws_kms_key.ecr.arn

  tags = {
    Component = "artifact-registry"
  }
}

output "ecr_repository_url" {
  value = module.ecr.repository_url
}
```

## Requirements

| Name      | Version |
|-----------|---------|
| terraform | >= 1.5  |
| aws       | ~> 5.0  |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `repository_name` | Name of the ECR repository (lowercase letters, digits, `.` `_` `-` `/`). | `string` | n/a | yes |
| `force_delete` | Delete the repository even if it still contains images. | `bool` | `false` | no |
| `kms_key_arn` | Customer-managed KMS key ARN for encryption. `null` uses AES256. | `string` | `null` | no |
| `untagged_image_expiry_days` | Days after push before untagged images expire. | `number` | `7` | no |
| `max_tagged_image_count` | Keep only the last N tagged images. `null` keeps all tagged images. | `number` | `null` | no |
| `tags` | Tags applied to every taggable resource. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `repository_url` | Repository URL used for `docker push` and `docker pull`. |
| `repository_arn` | Repository ARN, for IAM policies. |
| `repository_name` | Repository name. |
| `registry_id` | Registry (AWS account) ID that owns the repository. |

## Resources

| Name | Type |
|------|------|
| `aws_ecr_repository.this` | resource |
| `aws_ecr_lifecycle_policy.this` | resource |

## Notes

- Because tags are immutable, CI must push a unique tag per build (for example a semantic version or the git SHA). Pushing an existing tag fails.
- The tagged-image retention rule matches every tag (`tagPatternList = ["*"]`). Leave `max_tagged_image_count` as `null` if released versions must be kept indefinitely for audit.
- `aws_ecr_lifecycle_policy` does not support tags, so `tags` is applied to the repository only.
