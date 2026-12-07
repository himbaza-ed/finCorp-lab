# backup-dr

AWS Backup with cross-region copy for FinCorp disaster recovery.

## Purpose

FinCorp must be able to restore its critical database in another region within 30 minutes. This module creates the primary-region side of that plan:

- an **AWS Backup vault** (optionally encrypted with a customer managed KMS key);
- a **backup plan** with a daily rule (default `cron(0 3 * * ? *)`, UTC) whose recovery points are **copied to a vault in another region** with their own retention;
- an **IAM service role** assumable by `backup.amazonaws.com`, with the AWS managed policies `AWSBackupServiceRolePolicyForBackup` and `AWSBackupServiceRolePolicyForRestores` attached;
- a **backup selection** that picks up every resource tagged `selection_tag_key = selection_tag_value` (`STRINGEQUALS`).

The destination (DR) vault is **not** created here. Create it in the DR region with a separate, aliased provider and pass its ARN in `destination_vault_arn`. If that vault uses a customer managed KMS key, the key policy must allow the backup role to use it.

The module has no provider block. It uses whichever `aws` provider the caller passes, and that provider's region is the primary region. The `tags` map is applied to the vault, plan, IAM role and the recovery points the plan creates, on top of any provider `default_tags`.

## Usage

```hcl
provider "aws" {
  alias  = "dr"
  region = "eu-west-1"
}

resource "aws_backup_vault" "dr" {
  provider = aws.dr
  name     = "fincorp-dr-vault"
}

module "backup_dr" {
  source = "./modules/backup-dr"

  vault_name            = "fincorp-primary-vault"
  kms_key_arn           = null
  schedule              = "cron(0 3 * * ? *)"
  retention_days        = 35
  destination_vault_arn = aws_backup_vault.dr.arn
  copy_retention_days   = 35

  selection_tag_key   = "Backup"
  selection_tag_value = "daily-dr"

  tags = {
    Component = "backup-dr"
  }
}
```

Tag the RDS instance (or any other supported resource) with `Backup = daily-dr` and it will be backed up daily and copied to the DR region.

## Requirements

| Name      | Version |
|-----------|---------|
| terraform | >= 1.5  |
| aws       | ~> 5.0  |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `destination_vault_arn` | ARN of the DR backup vault in another region (created outside this module) that receives a copy of every recovery point. | `string` | n/a | yes |
| `vault_name` | Name of the primary AWS Backup vault created in the provider's region. | `string` | `"fincorp-primary-vault"` | no |
| `kms_key_arn` | ARN of a customer managed KMS key used to encrypt the vault. Null uses the AWS managed `aws/backup` key. | `string` | `null` | no |
| `vault_force_destroy` | Allow the vault to be destroyed even when it still holds recovery points. | `bool` | `false` | no |
| `plan_name` | Name of the AWS Backup plan. | `string` | `"fincorp-daily-dr-plan"` | no |
| `rule_name` | Name of the daily backup rule inside the plan. | `string` | `"daily-with-cross-region-copy"` | no |
| `schedule` | AWS Backup schedule expression for the daily rule, in UTC. | `string` | `"cron(0 3 * * ? *)"` | no |
| `start_window_minutes` | Minutes after the scheduled time within which a job must start (min 60). | `number` | `60` | no |
| `completion_window_minutes` | Minutes after a job starts within which it must complete (min 120; AWS requires at least start window + 60). | `number` | `180` | no |
| `retention_days` | Days recovery points are kept in the primary vault. | `number` | `35` | no |
| `copy_retention_days` | Days copied recovery points are kept in the destination (DR) vault. | `number` | `35` | no |
| `role_name` | Name of the IAM role AWS Backup assumes. | `string` | `"fincorp-aws-backup-role"` | no |
| `selection_name` | Name of the backup selection. | `string` | `"fincorp-tagged-resources"` | no |
| `selection_tag_key` | Tag key that marks a resource for backup. | `string` | `"Backup"` | no |
| `selection_tag_value` | Tag value (`STRINGEQUALS`) that marks a resource for backup. | `string` | `"daily-dr"` | no |
| `tags` | Tags applied to every taggable resource and to created recovery points. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `vault_arn` | ARN of the primary AWS Backup vault. |
| `plan_id` | ID of the AWS Backup plan. |
| `role_arn` | ARN of the IAM role AWS Backup assumes for backup and restore jobs. |

## Resources

| Name | Type |
|------|------|
| `aws_backup_vault.this` | resource |
| `aws_backup_plan.this` | resource |
| `aws_backup_selection.this` | resource |
| `aws_iam_role.backup` | resource |
| `aws_iam_role_policy_attachment.backup` | resource |
| `aws_iam_role_policy_attachment.restores` | resource |
| `aws_iam_policy_document.backup_assume_role` | data source |
| `aws_partition.current` | data source |
