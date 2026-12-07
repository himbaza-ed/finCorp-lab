# DR drill runbook: restore FinCorp's database in us-west-2

This is the brief's disaster-recovery exercise, step by step:

1. RDS runs in **us-east-1**.
2. AWS Backup takes a backup and copies it to **us-west-2**.
3. A "region failure" is simulated by **deleting the primary database**.
4. The database is **restored in us-west-2** from the copied backup, **within 30 minutes**.

Every step says what evidence to capture for the documentation and the live walkthrough.

> **Shared sandbox.** Every destructive command below names one exact resource, and each one
> is preceded by a check of that resource's `Project` tag. Never replace an identifier with a
> wildcard, a filter or a loop, and stop if any check fails.

## What Terraform already built

| In | What | Why it matters for the drill |
|---|---|---|
| us-east-1 | `fincorp-lab-primary` RDS (PostgreSQL, encrypted, private) | The database to protect |
| us-east-1 | Backup plan: daily 03:00 UTC, copy to the DR vault | Produces the backups and copies automatically |
| us-west-2 | DR backup vault | Holds the copied recovery points |
| us-west-2 | VPC, DB subnet group, security group | Somewhere for the restored database to land, so the restore is one call |

## Timing: what the 30 minutes covers

The brief's target is the **restore**: the clock starts when the primary is deleted (T0) and
stops when the restored database in us-west-2 is `available` (T1). Record both times.

Waiting for a backup and its cross-region copy happens **before** T0 and is not part of the
30 minutes. It can take a while for a fresh database, so do Phase 1 well ahead of the walkthrough.

## Before you start

- Run the commands in **bash** with the AWS CLI v2, `jq` and credentials for the lab account.
  [AWS CloudShell](https://console.aws.amazon.com/cloudshell/) in us-east-1 has all of these,
  and bash is its default shell. Some blocks use bash-only syntax, so don't paste them into `sh`.
- Run the blocks in order in **one** shell session: later blocks use variables earlier ones set.
- `terraform apply` has completed, and you are in the `terraform/` directory, where its state is (or have the outputs copied).
- **Applying and deleting are your decisions.** This runbook only describes the commands.

Load every value the drill needs from Terraform's outputs:

```bash
export PRIMARY_REGION="$(terraform output -raw primary_region)"
export DR_REGION="$(terraform output -raw dr_region)"

export DB_ID="$(terraform output -raw rds_identifier)"
export DB_ARN="$(terraform output -raw rds_instance_arn)"

export BACKUP_ROLE_ARN="$(terraform output -raw backup_role_arn)"
export PRIMARY_VAULT_ARN="$(terraform output -raw backup_primary_vault_arn)"
export PRIMARY_VAULT="${PRIMARY_VAULT_ARN##*:backup-vault:}"

export DR_VAULT_ARN="$(terraform output -raw dr_backup_vault_arn)"
export DR_VAULT="$(terraform output -raw dr_backup_vault_name)"
export DR_SUBNET_GROUP="$(terraform output -raw dr_db_subnet_group_name)"
export DR_SG="$(terraform output -raw dr_security_group_id)"

# The value of every resource's Project tag. Destructive steps only run when a resource's
# Project tag equals this.
export PROJECT="$(terraform output -raw project_name)"

# The restored database's identifier. It must not already exist in us-west-2.
export RESTORED_ID="${PROJECT}-restored"

# The primary's CostCenter tag, captured now so the restored database can carry it later.
export COST_CENTER="$(aws rds list-tags-for-resource --region "$PRIMARY_REGION" --resource-name "$DB_ARN" \
  --query 'TagList[?Key==`CostCenter`].Value | [0]' --output text)"

env | grep -E '^(PRIMARY|DR|DB|BACKUP|RESTORED|PROJECT|COST_CENTER)(_|=)' | sort

for v in PROJECT COST_CENTER DB_ARN DR_VAULT_ARN BACKUP_ROLE_ARN; do
  case "${!v}" in ""|None) echo "WARNING: $v is empty or None. Fix this before going on." ;; esac
done
```

Check the printed `PROJECT` and `COST_CENTER` values: the delete guards and the restored
database's tags depend on them.

Sanity check: the primary exists, is tagged for this project, and is marked for backup:

```bash
aws rds describe-db-instances --region "$PRIMARY_REGION" --db-instance-identifier "$DB_ID" \
  --query 'DBInstances[0].{id:DBInstanceIdentifier,status:DBInstanceStatus,encrypted:StorageEncrypted,public:PubliclyAccessible,deletionProtection:DeletionProtection}'

aws rds list-tags-for-resource --region "$PRIMARY_REGION" --resource-name "$DB_ARN" \
  --query 'TagList[?Key==`Project` || Key==`CostCenter` || Key==`Backup`]' --output table
```

**Evidence:** both outputs. Expect `encrypted: true`, `public: false`, and `Project`,
`CostCenter` and `Backup = <project>-daily-dr` tags.

## Phase 1: get a backup copied to us-west-2 (before the walkthrough)

Choose one.

### Option A: wait for the scheduled backup

The plan runs daily at 03:00 UTC and copies each recovery point to the DR vault on its own.
After it has run, skip to [Confirm the copy is in us-west-2](#confirm-the-copy-is-in-us-west-2).

### Option B: run a backup now

An on-demand backup does **not** run the plan's copy action, so you start the copy yourself.
Both get a 7-day lifecycle so drill-only recovery points don't pile up.

Each step runs only if the one before it succeeded. A refused `start-*` call, a failed job, or
a state that can't be read stops it with a message instead of looping or carrying on.

```bash
# 1. Back up the primary into the primary vault.
BACKUP_OK=""
BACKUP_JOB_ID="$(aws backup start-backup-job --region "$PRIMARY_REGION" \
  --backup-vault-name "$PRIMARY_VAULT" \
  --resource-arn "$DB_ARN" \
  --iam-role-arn "$BACKUP_ROLE_ARN" \
  --lifecycle DeleteAfterDays=7 \
  --query BackupJobId --output text)"
echo "Backup job: ${BACKUP_JOB_ID:-<none>}"

if [ -z "$BACKUP_JOB_ID" ] || [ "$BACKUP_JOB_ID" = "None" ]; then
  echo "start-backup-job was refused (see the error above): stop here."
else
  while :; do
    STATE="$(aws backup describe-backup-job --region "$PRIMARY_REGION" --backup-job-id "$BACKUP_JOB_ID" --query State --output text)"
    echo "$(date -u +%H:%M:%S) ${STATE:-<unreadable>}"
    case "$STATE" in
      COMPLETED) BACKUP_OK=1; break ;;
      FAILED|ABORTED|EXPIRED|"") echo "Backup job ${STATE:-state unreadable}: stop here."; break ;;
    esac
    sleep 30
  done
fi
```

```bash
# 2. Copy that recovery point to the DR vault. Runs only if step 1 completed.
COPY_OK=""
if [ -z "$BACKUP_OK" ]; then
  echo "The backup did not complete: not starting the copy."
else
  SOURCE_RP_ARN="$(aws backup describe-backup-job --region "$PRIMARY_REGION" --backup-job-id "$BACKUP_JOB_ID" \
    --query RecoveryPointArn --output text)"
  COPY_JOB_ID="$(aws backup start-copy-job --region "$PRIMARY_REGION" \
    --recovery-point-arn "$SOURCE_RP_ARN" \
    --source-backup-vault-name "$PRIMARY_VAULT" \
    --destination-backup-vault-arn "$DR_VAULT_ARN" \
    --iam-role-arn "$BACKUP_ROLE_ARN" \
    --lifecycle DeleteAfterDays=7 \
    --query CopyJobId --output text)"
  echo "Copy job: ${COPY_JOB_ID:-<none>}"

  if [ -z "$COPY_JOB_ID" ] || [ "$COPY_JOB_ID" = "None" ]; then
    echo "start-copy-job was refused (see the error above): stop here."
  else
    while :; do
      STATE="$(aws backup describe-copy-job --region "$PRIMARY_REGION" --copy-job-id "$COPY_JOB_ID" --query CopyJob.State --output text)"
      echo "$(date -u +%H:%M:%S) ${STATE:-<unreadable>}"
      case "$STATE" in
        COMPLETED) COPY_OK=1; break ;;
        FAILED|ABORTED|"") echo "Copy job ${STATE:-state unreadable}: stop here."; break ;;
      esac
      sleep 30
    done
  fi
fi
```

**Evidence:** the backup and copy job IDs, and the `COMPLETED` lines with their timestamps.

### Confirm the copy is in us-west-2

Find the newest completed recovery point for this database in the DR vault. This is what you
restore from.

```bash
export DR_RP_ARN="$(aws backup list-recovery-points-by-backup-vault --region "$DR_REGION" \
  --backup-vault-name "$DR_VAULT" \
  --by-resource-arn "$DB_ARN" \
  --query 'reverse(sort_by(RecoveryPoints[?Status==`COMPLETED`], &CreationDate))[0].RecoveryPointArn' \
  --output text)"
echo "Restore from: $DR_RP_ARN"

aws backup describe-recovery-point --region "$DR_REGION" \
  --backup-vault-name "$DR_VAULT" --recovery-point-arn "$DR_RP_ARN" \
  --query '{created:CreationDate,status:Status,source:SourceBackupVaultArn,encrypted:IsEncrypted}'
```

If `DR_RP_ARN` is `None`, there is no copy yet. **Do not continue**: deleting the primary now
would leave nothing to restore.

**Evidence:** the recovery point ARN, its creation time in us-west-2, and its source vault in
us-east-1. The gap between this creation time and T0 is the drill's **RPO** (how much data a
real failure would lose).

### Optional: prove data survives the restore

Neither VPC has an internet gateway, a NAT gateway or compute, so nothing outside AWS can reach
either database. To show a row surviving the restore, you need a shell inside the VPC.

One way in, not part of this repo's Terraform and untested here, is an
[AWS CloudShell VPC environment](https://docs.aws.amazon.com/cloudshell/latest/userguide/creating-vpc-environment.html)
in one of the private subnets. The primary's security group already allows the VPC's CIDR.
That environment has no internet access, so `psql` must already be available in it, and you
fetch the master password from your normal shell first (it is in Secrets Manager:
`terraform output -raw rds_master_user_secret_arn`).

If you do it, run this **before Phase 1's backup** so the row is in the backup:

```sql
CREATE TABLE IF NOT EXISTS dr_drill (id serial PRIMARY KEY, note text, written_at timestamptz DEFAULT now());
INSERT INTO dr_drill (note) VALUES ('written before the backup');
SELECT * FROM dr_drill;
```

If you skip this, the evidence is the restored instance's metadata in Phase 4, which shows the
same database name, engine and encryption, restored from the copied recovery point.

## Phase 2: simulate the region failure (T0)

### 2.1 Turn off deletion protection, deliberately

The primary has deletion protection on by default. Turn it off through Terraform, so code and
reality stay in step. In `terraform/terraform.tfvars`:

```hcl
rds_deletion_protection = false
```

Then plan and apply, and check that the plan changes only `deletion_protection` on the primary.
**Plan and apply are your call.**

### 2.2 Check the target, then delete it

The delete runs only if the instance's `Project` tag equals `$PROJECT`. If the check fails,
nothing is deleted. T0 is recorded only once AWS has accepted the delete, so a refused delete
(for example, deletion protection still on) records no T0.

```bash
T0=""
PROJECT_TAG="$(aws rds list-tags-for-resource --region "$PRIMARY_REGION" --resource-name "$DB_ARN" \
  --query 'TagList[?Key==`Project`].Value | [0]' --output text)"
echo "Project tag on $DB_ID: $PROJECT_TAG (expected $PROJECT)"

if [ -n "$PROJECT" ] && [ "$PROJECT" != "None" ] && [ "$PROJECT_TAG" = "$PROJECT" ]; then
  if aws rds delete-db-instance --region "$PRIMARY_REGION" \
       --db-instance-identifier "$DB_ID" \
       --skip-final-snapshot \
       --delete-automated-backups; then
    export T0="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; echo "T0 = $T0"
  else
    echo "delete-db-instance was refused (see the error above): T0 not recorded."
  fi
else
  echo "Tag mismatch: NOT deleting $DB_ID."
fi
```

`--skip-final-snapshot` is deliberate: a region that has failed can't take one. Deleting the
instance also deletes its Secrets Manager master password, so the restored database gets a new
one in Phase 4.

**Evidence:** T0 and the `delete-db-instance` response (`DBInstanceStatus: deleting`).

## Phase 3: restore in us-west-2

### 3.1 Build the restore settings

Start from the recovery point's own restore metadata, then make it fit the DR region:

- the pre-built subnet group and security group, private and single-AZ;
- **deletion protection off**, so Phase 5 can clean it up (the backup was taken while the
  primary had protection on, and the restored instance would otherwise inherit it);
- none of the us-east-1-only settings (availability zone, parameter group, option group), which
  don't exist in us-west-2;
- no `DBName`: RDS doesn't accept it when restoring PostgreSQL from a snapshot. The database
  comes back with the name it had.

```bash
aws backup get-recovery-point-restore-metadata --region "$DR_REGION" \
  --backup-vault-name "$DR_VAULT" --recovery-point-arn "$DR_RP_ARN" \
  --query RestoreMetadata --output json \
| jq --arg id "$RESTORED_ID" --arg sng "$DR_SUBNET_GROUP" --arg sg "$DR_SG" '
    del(.AvailabilityZone, .DBParameterGroupName, .OptionGroupName, .DBName)
    + {
        DBInstanceIdentifier: $id,
        DBSubnetGroupName:    $sng,
        VpcSecurityGroupIds:  ([$sg] | tojson),
        MultiAZ:              "false",
        PubliclyAccessible:   "false",
        DeletionProtection:   "false"
      }' > restore-metadata.json

cat restore-metadata.json
```

Read `restore-metadata.json` before going on. The identifier, subnet group and security group
must be the DR ones, and `PubliclyAccessible` and `DeletionProtection` must be `"false"`.

### 3.2 Start the restore

T1 is recorded only when the restore job completed **and** the instance reports available. A
refused or failed restore records no T1, so it can't produce a false RTO.

```bash
RESTORE_OK=""; T1=""
RESTORE_JOB_ID="$(aws backup start-restore-job --region "$DR_REGION" \
  --recovery-point-arn "$DR_RP_ARN" \
  --iam-role-arn "$BACKUP_ROLE_ARN" \
  --resource-type RDS \
  --metadata file://restore-metadata.json \
  --query RestoreJobId --output text)"
echo "Restore job: ${RESTORE_JOB_ID:-<none>}"

if [ -z "$RESTORE_JOB_ID" ] || [ "$RESTORE_JOB_ID" = "None" ]; then
  echo "start-restore-job was refused (see the error above): stop here. T1 not recorded."
else
  while :; do
    STATE="$(aws backup describe-restore-job --region "$DR_REGION" --restore-job-id "$RESTORE_JOB_ID" --query Status --output text)"
    echo "$(date -u +%H:%M:%S) ${STATE:-<unreadable>}"
    case "$STATE" in
      COMPLETED) RESTORE_OK=1; break ;;
      FAILED|ABORTED|"")
        aws backup describe-restore-job --region "$DR_REGION" --restore-job-id "$RESTORE_JOB_ID" --query StatusMessage
        echo "Restore job ${STATE:-state unreadable}: stop here. T1 not recorded."; break ;;
    esac
    sleep 30
  done
fi

if [ -n "$RESTORE_OK" ]; then
  if aws rds wait db-instance-available --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID"; then
    export T1="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; echo "T1 = $T1"
  else
    echo "The wait timed out or failed: T1 not recorded. Run the wait block below."
  fi
fi
```

If the wait timed out while the instance was still coming up, wait again and record T1 then:

```bash
aws rds wait db-instance-available --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
  && { export T1="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; echo "T1 = $T1"; }
```

The backup role is the one Terraform created for the plan. IAM roles are global, and it has
`AWSBackupServiceRolePolicyForRestores` attached, so it works in us-west-2.

**Evidence:** the restore job ID, its `COMPLETED` line, and T1. **RTO = T1 − T0**, which must
be under 30 minutes.

## Phase 4: make the restored database usable and accountable

The restored instance was created by AWS Backup, not Terraform, so it is **untagged and not in
Terraform state**. Tag it straight away so it can be found and cleaned up in the shared account:

```bash
RESTORED_ARN="$(aws rds describe-db-instances --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
  --query 'DBInstances[0].DBInstanceArn' --output text)"

aws rds add-tags-to-resource --region "$DR_REGION" --resource-name "$RESTORED_ARN" --tags \
  Key=Project,Value="$PROJECT" \
  Key=CostCenter,Value="$COST_CENTER" \
  Key=Purpose,Value=dr-drill
```

Give it a master password managed by Secrets Manager in us-west-2 (the us-east-1 secret went
with the primary):

```bash
aws rds modify-db-instance --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
  --manage-master-user-password --apply-immediately
```

Record the restored database's state:

```bash
aws rds describe-db-instances --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
  --query 'DBInstances[0].{id:DBInstanceIdentifier,status:DBInstanceStatus,engine:Engine,version:EngineVersion,db:DBName,encrypted:StorageEncrypted,public:PubliclyAccessible,subnetGroup:DBSubnetGroup.DBSubnetGroupName,endpoint:Endpoint.Address,created:InstanceCreateTime}'
```

If you wrote a row in [Prove data survives the restore](#optional-prove-data-survives-the-restore),
read it back from a shell in the DR VPC: `SELECT * FROM dr_drill;`

**Evidence:** the tag command's success, and the describe output: status `available`, region
us-west-2, the DR subnet group, `encrypted: true`, `public: false`, the same database name.

## Evidence checklist

| Item | Where it comes from |
|---|---|
| Primary was encrypted, private and tagged for backup | Before you start |
| Backup and copy job IDs and completion times (Option B), or the scheduled run (Option A) | Phase 1 |
| Recovery point ARN and creation time in us-west-2 | Phase 1, confirm the copy |
| RPO: recovery point creation time to T0 | Phase 1 and Phase 2 |
| T0 and the delete response | Phase 2 |
| Restore job ID and completion | Phase 3 |
| T1, and **RTO = T1 − T0 < 30 min** | Phase 3 |
| Restored instance: available, us-west-2, encrypted, private, tagged | Phase 4 |
| Optional: the `dr_drill` row before and after | Optional data check |

Screenshots of the AWS Backup console (jobs, the DR vault's recovery points) and the RDS console
in us-west-2 make good walkthrough material alongside these outputs.

## Phase 5: clean up

### 5.1 Delete the restored database

It is outside Terraform, so `terraform destroy` will not remove it. The delete runs only if it
carries both `Project = $PROJECT` and `Purpose = dr-drill`, the tags Phase 4 put on it. If it
still has deletion protection on (Phase 3.1 turns it off, but check), the same guarded block
turns it off first, so cleanup can't leave a billed instance behind:

```bash
RESTORED_ARN="$(aws rds describe-db-instances --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
  --query 'DBInstances[0].DBInstanceArn' --output text)"
TAGS="$(aws rds list-tags-for-resource --region "$DR_REGION" --resource-name "$RESTORED_ARN" --output json)"
R_PROJECT="$(jq -r '.TagList[] | select(.Key=="Project") | .Value' <<<"$TAGS")"
R_PURPOSE="$(jq -r '.TagList[] | select(.Key=="Purpose") | .Value' <<<"$TAGS")"
echo "$RESTORED_ID: Project=$R_PROJECT Purpose=$R_PURPOSE"

if [ -n "$PROJECT" ] && [ "$PROJECT" != "None" ] && [ "$R_PROJECT" = "$PROJECT" ] && [ "$R_PURPOSE" = "dr-drill" ]; then
  PROTECTED="$(aws rds describe-db-instances --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
    --query 'DBInstances[0].DeletionProtection' --output text)"
  if [ "$PROTECTED" = "True" ]; then
    echo "Deletion protection is on: turning it off first."
    aws rds modify-db-instance --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID" \
      --no-deletion-protection --apply-immediately >/dev/null \
    && aws rds wait db-instance-available --region "$DR_REGION" --db-instance-identifier "$RESTORED_ID"
  fi
  aws rds delete-db-instance --region "$DR_REGION" \
    --db-instance-identifier "$RESTORED_ID" \
    --skip-final-snapshot \
    --delete-automated-backups
else
  echo "Tags don't match: NOT deleting $RESTORED_ID."
fi
```

Its Secrets Manager secret is deleted with it.

### 5.2 Bring the primary back

Terraform state still lists the deleted primary, so the next plan shows it being created again.
Set deletion protection back on in `terraform/terraform.tfvars`:

```hcl
rds_deletion_protection = true
```

Then plan and apply (your call). The new primary gets a new master password in Secrets Manager.

### 5.3 Recovery points

Option B's recovery points expire after 7 days on their own. The scheduled plan's recovery
points follow `backup_retention_days` and `backup_copy_retention_days` (35 days by default).
The vaults can't be deleted while they hold recovery points, which is intentional.

## If something goes wrong

| Symptom | Likely cause | What to do |
|---|---|---|
| `DR_RP_ARN` is `None` | No copy in the DR vault yet | Wait for the copy job, or run Phase 1 Option B. Do not delete the primary. |
| A `start-*` call prints an error and the block says it was refused | Wrong role, vault or ARN, or (for the restore) a metadata key AWS rejects outright | Read the CLI error. Check the variables from "Before you start". For the restore, fix `restore-metadata.json` and rerun 3.2 |
| A wait loop stops with "state unreadable" | `describe-*` failed, e.g. expired credentials | Refresh credentials and rerun that block. The job keeps running in AWS |
| Phase 2 delete refused: deletion protection | Step 2.1 not applied | Apply `rds_deletion_protection = false`, then rerun 2.2. No T0 was recorded |
| Restore job `FAILED`, invalid parameter | A us-east-1-only key, or `DBName`, is still in the metadata | Read `StatusMessage`, remove that key from `restore-metadata.json`, rerun 3.2 |
| Restore job `FAILED`, subnet group or security group | The DR resources don't match the metadata | Check `DR_SUBNET_GROUP` and `DR_SG` against `terraform output` |
| `wait db-instance-available` times out | Restore still in progress | Run the follow-up wait block in 3.2; T1 is when it reports available |
| Phase 5.1 delete refused: deletion protection | Restored instance inherited it | The 5.1 block turns it off when it sees it; if it was refused anyway, rerun 5.1 |
| `COST_CENTER` printed as `None` | The primary has no `CostCenter` tag | Stop and fix the tagging (`cost_center` in `terraform/terraform.tfvars`) before the drill |
