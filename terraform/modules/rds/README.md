# RDS module

FinCorp's primary database for the disaster-recovery exercise: a private, encrypted RDS instance (PostgreSQL by default) with its own subnet group, security group and parameter group.

What it enforces:

- Storage encryption is always on (AWS managed `aws/rds` key, or your own via `kms_key_id`).
- No passwords in code or state: `manage_master_user_password = true` makes RDS generate and store the master password in Secrets Manager.
- Never publicly accessible. The security group opens only the DB port, only to the CIDR blocks and/or security groups you list; `0.0.0.0/0` is rejected, and the plan fails if both lists are empty.
- Automated backups are kept for 1–35 days (default 7), so point-in-time restore and cross-region backup replication work. Tags are copied to snapshots.
- Deletion protection is on by default, and a final snapshot (`<identifier>-final`) is taken on deletion unless you set `skip_final_snapshot = true`.

The module has no provider block. It inherits the caller's `aws` provider, including its `default_tags`, and adds `var.tags` plus a `Name` tag to every resource.

## Usage

```hcl
module "rds" {
  source = "./modules/rds"

  identifier = "fincorp-primary"

  vpc_id                     = module.vpc.vpc_id
  subnet_ids                 = module.vpc.private_subnet_ids
  allowed_security_group_ids = [module.app.security_group_id]
  allowed_cidr_blocks        = ["10.0.0.0/16"]

  engine         = "postgres"
  engine_version = "16"
  family         = "postgres16"
  instance_class = "db.t3.micro"

  allocated_storage = 20
  db_name           = "fincorp"
  username          = "fincorp_admin"

  multi_az                = true
  backup_retention_period = 7
  deletion_protection     = true

  parameters = [
    { name = "rds.force_ssl", value = "1" },
    { name = "log_min_duration_statement", value = "500" },
  ]

  tags = {
    Environment = "dr-lab"
  }
}
```

Applications read the credentials from the secret named in `master_user_secret_arn`.

To tear the instance down at the end of the lab, first apply with `deletion_protection = false`. Then either keep the final snapshot (the default) or also set `skip_final_snapshot = true`.

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.5 |
| aws | ~> 5.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `identifier` | RDS instance identifier; also the name prefix for the subnet, security and parameter groups. | `string` | n/a | yes |
| `vpc_id` | VPC in which the security group is created. | `string` | n/a | yes |
| `subnet_ids` | Private subnet IDs for the DB subnet group (at least two AZs). | `list(string)` | n/a | yes |
| `tags` | Tags applied to every taggable resource. | `map(string)` | `{}` | no |
| `port` | DB port; the only port opened in the security group. | `number` | `5432` | no |
| `allowed_cidr_blocks` | IPv4 CIDRs allowed on the DB port. `/0` is rejected. | `list(string)` | `[]` | no |
| `allowed_security_group_ids` | Security group IDs allowed on the DB port. | `list(string)` | `[]` | no |
| `family` | Parameter group family (e.g. `postgres16`). | `string` | `"postgres16"` | no |
| `parameters` | Optional parameters: `{ name, value, apply_method = "immediate" \| "pending-reboot" }`. | `list(object)` | `[]` | no |
| `engine` | Database engine. | `string` | `"postgres"` | no |
| `engine_version` | Engine version (a major version lets RDS pick the latest minor). | `string` | `"16"` | no |
| `instance_class` | RDS instance class. | `string` | `"db.t3.micro"` | no |
| `allocated_storage` | Initial storage in GiB (20–65536). | `number` | `20` | no |
| `max_allocated_storage` | Storage autoscaling ceiling in GiB; `null` disables autoscaling. | `number` | `null` | no |
| `storage_type` | `gp2`, `gp3`, `io1` or `io2`. | `string` | `"gp3"` | no |
| `db_name` | Initial database name; `null` creates none. | `string` | `"fincorp"` | no |
| `username` | Master username (password is managed in Secrets Manager). | `string` | `"fincorp_admin"` | no |
| `kms_key_id` | Customer managed KMS key ARN for storage encryption; `null` uses `aws/rds`. | `string` | `null` | no |
| `master_user_secret_kms_key_id` | KMS key for the master user secret; `null` uses `aws/secretsmanager`. | `string` | `null` | no |
| `multi_az` | Deploy a standby in a second AZ. | `bool` | `true` | no |
| `backup_retention_period` | Days to keep automated backups (1–35). | `number` | `7` | no |
| `backup_window` | Daily UTC backup window (`hh24:mi-hh24:mi`); `null` lets AWS choose. | `string` | `null` | no |
| `maintenance_window` | Weekly UTC maintenance window (`ddd:hh24:mi-ddd:hh24:mi`); `null` lets AWS choose. | `string` | `null` | no |
| `auto_minor_version_upgrade` | Apply minor engine upgrades automatically. | `bool` | `true` | no |
| `apply_immediately` | Apply changes immediately instead of in the maintenance window. | `bool` | `false` | no |
| `deletion_protection` | Enable deletion protection. | `bool` | `true` | no |
| `skip_final_snapshot` | Skip the final snapshot on deletion. | `bool` | `false` | no |
| `final_snapshot_identifier` | Final snapshot name; `null` means `<identifier>-final`. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `db_instance_arn` | ARN of the RDS instance (source for cross-region snapshot copies or replicas). |
| `endpoint` | Connection endpoint in `address:port` form. |
| `address` | Hostname of the instance, without the port. |
| `port` | Port the instance listens on. |
| `identifier` | Identifier of the RDS instance. |
| `security_group_id` | ID of the security group attached to the instance. |
| `db_subnet_group_name` | Name of the DB subnet group. |
| `db_parameter_group_name` | Name of the DB parameter group. |
| `master_user_secret_arn` | ARN of the Secrets Manager secret holding the master credentials. |
