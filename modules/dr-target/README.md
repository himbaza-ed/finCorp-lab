# dr-target

Everything that must already exist in the **DR region** for FinCorp's database to be restored
there within the brief's 30-minute target.

| Resource | Why it exists before a disaster |
|---|---|
| `aws_backup_vault` | Receives the cross-region copy of every recovery point. Its ARN is the `backup-dr` module's `destination_vault_arn`. |
| `aws_db_subnet_group` | A restore must name a subnet group in the target region. Without one, the drill starts with network setup. |
| `aws_security_group` + ingress rules | The restored instance needs a security group in the DR VPC that allows the DB port. |

With these in place, the drill is one restore call plus waiting for the instance to come up.

Call it with the DR-region provider and the DR VPC:

```hcl
module "dr_target" {
  source    = "./modules/dr-target"
  providers = { aws = aws.dr }

  name                = "fincorp-lab-dr"
  vault_name          = "fincorp-lab-dr-vault"
  vpc_id              = module.vpc_dr.vpc_id
  subnet_ids          = module.vpc_dr.private_subnet_ids
  db_port             = 5432
  allowed_cidr_blocks = [module.vpc_dr.vpc_cidr_block]
}
```

## Restoring during the drill

The copied recovery points are in `vault_name`. A restore uses this module's outputs:

```sh
aws backup start-restore-job --region us-west-2 \
  --recovery-point-arn <copied recovery point ARN> \
  --iam-role-arn <backup-dr role_arn> \
  --metadata '{"DBInstanceIdentifier":"fincorp-lab-restored",
               "DBSubnetGroupName":"<db_subnet_group_name>",
               "VpcSecurityGroupIds":"[\"<security_group_id>\"]",
               "MultiAZ":"false","PubliclyAccessible":"false"}'
```

Restore jobs need a role that AWS Backup can assume with restore permissions. The
`backup-dr` module's role has `AWSBackupServiceRolePolicyForRestores` attached, and IAM roles are
global, so it works in the DR region too.

## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:---:|
| `name` | Prefix for the subnet group and security group | `string` | n/a | yes |
| `vault_name` | Destination backup vault name | `string` | n/a | yes |
| `kms_key_arn` | Customer managed KMS key in the DR region; null uses the AWS managed key | `string` | `null` | no |
| `vault_force_destroy` | Let destroy delete a vault that still holds DR copies | `bool` | `false` | no |
| `vpc_id` | DR VPC ID | `string` | n/a | yes |
| `subnet_ids` | DR private subnets, at least two AZs | `list(string)` | n/a | yes |
| `db_port` | Restored database port (match the primary) | `number` | `5432` | no |
| `allowed_cidr_blocks` | CIDRs allowed on `db_port`; non-empty, no `/0` | `list(string)` | n/a | yes |
| `tags` | Tags for every taggable resource, on top of provider `default_tags` | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|---|---|
| `vault_arn` | Destination vault ARN, for `backup-dr`'s `destination_vault_arn` |
| `vault_name` | Destination vault name |
| `db_subnet_group_name` | Subnet group to restore into |
| `security_group_id` | Security group for the restored instance |

## Notes

- This module has no provider block. The root passes the DR provider with `providers = { aws = aws.dr }`.
- The restored database is created by the drill, not by Terraform, so it is not in state.
  Delete it by its identifier after the drill.
