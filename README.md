# FinCorp: the "Immutable and Indestructible" pipeline

FinCorp needs a **secure, auditable software supply chain** and a **disaster recovery plan that
restores its critical database in another region within 30 minutes**. This repository is the
Terraform for both, plus the application the pipeline builds and the runbook for the DR drill.

Lab brief: [FinCorp.md](https://github.com/AmaliTech-Training-Academy/DevOps-Labs/blob/main/Artifact%20management/FinCorp.md)

> **Status:** the code is complete and checked: `terraform fmt` and `terraform validate` pass on
> the root and every module, and a GitHub Actions workflow runs both on every pull request. It
> has **not been deployed**: no `plan`, `apply` or AWS call has been run. [Deploying](#deploying) and the [DR drill runbook](docs/dr-drill-runbook.md) describe
> how to run it.

## Contents

- [How the brief is met](#how-the-brief-is-met)
- [Architecture](#architecture)
- [Part 1: the artifact pipeline](#part-1-the-artifact-pipeline)
- [Part 2: cross-region disaster recovery](#part-2-cross-region-disaster-recovery)
- [Security and the shared account](#security-and-the-shared-account)
- [Repository layout](#repository-layout)
- [Deploying](#deploying)
- [Configuration](#configuration)
- [Tearing down](#tearing-down)
- [Known limitations](#known-limitations)

## How the brief is met

| Brief requirement | How | Where |
|---|---|---|
| AWS CodeArtifact as an upstream proxy for npm and pip | One CodeArtifact domain with an npm store (`public:npmjs`) and a PyPI store (`public:pypi`), both upstreams of the repository builds read from | [`terraform/modules/codeartifact`](terraform/modules/codeartifact) |
| A pipeline that builds the app and pushes the Docker image to ECR | CodePipeline (GitHub source) → CodeBuild builds `app/` and pushes it to ECR | [`terraform/modules/pipeline`](terraform/modules/pipeline), [`app/`](app) |
| ECR with Image Scanning on | `scan_on_push = true` | [`terraform/modules/ecr`](terraform/modules/ecr) |
| ECR with Tag Immutability on | `image_tag_mutability = "IMMUTABLE"`, hardcoded; images are tagged with the commit ID | [`terraform/modules/ecr`](terraform/modules/ecr) |
| **The build must fail on High or Critical vulnerabilities** | Two gates in the buildspec, threshold hardcoded to `HIGH,CRITICAL`: Trivy scans before the push, then ECR's scan-on-push findings are checked after it | [`terraform/modules/pipeline/buildspec.yml`](terraform/modules/pipeline/buildspec.yml) |
| RDS database in us-east-1 | Encrypted, private PostgreSQL in two private subnets, password in Secrets Manager | [`terraform/modules/rds`](terraform/modules/rds), [`terraform/modules/vpc`](terraform/modules/vpc) |
| AWS Backup daily snapshots, copied to us-west-2 | Daily plan (03:00 UTC) with a `copy_action` to a vault in us-west-2 | [`terraform/modules/backup-dr`](terraform/modules/backup-dr), [`terraform/modules/dr-target`](terraform/modules/dr-target) |
| Simulate a region failure by deleting the primary | Runbook Phase 2, guarded by a `Project` tag check | [`docs/dr-drill-runbook.md`](docs/dr-drill-runbook.md) |
| Restore in us-west-2 from the copied backup, within 30 minutes | A subnet group, security group and vault are pre-built in us-west-2, so the restore is one call; the runbook records T0 and T1 | [`terraform/modules/dr-target`](terraform/modules/dr-target), [`docs/dr-drill-runbook.md`](docs/dr-drill-runbook.md) |
| Document everything | This README, a README per module, and the runbook | |

## Architecture

![FinCorp architecture: artifact pipeline in us-east-1, RDS with AWS Backup copying to a DR vault in us-west-2](docs/diagrams/architecture.png)

The diagram uses the official AWS architecture icons and is drawn as code with the Python
[`diagrams`](https://diagrams.mingrammer.com/) library: [`docs/diagrams/architecture.py`](docs/diagrams/architecture.py).
To regenerate it after an architecture change (needs Graphviz on `PATH`):

```bash
uv run --no-project --python 3.12 --with diagrams python docs/diagrams/architecture.py
```

Everything is in one Terraform root with two AWS providers: the default one for us-east-1 and
an aliased one (`aws.dr`) for us-west-2. Every resource carries `Project` and `CostCenter` tags
from the providers' `default_tags`.

## Part 1: the artifact pipeline

```mermaid
flowchart TD
  push[Push to main] --> src[Source: GitHub via CodeStar connection<br/>commit ID passed on]
  src --> b1[Install Trivy at a pinned version,<br/>checked against its SHA-256 checksums]
  b1 --> b2{Tag = commit ID<br/>already in ECR?}
  b2 -->|yes| stop0[Fail: tags are immutable,<br/>push a new commit]
  b2 -->|no| b3[docker build app/<br/>pip resolves through CodeArtifact]
  b3 --> g1{Gate 1: Trivy<br/>any HIGH or CRITICAL?}
  g1 -->|yes| stop1[Fail: nothing is pushed]
  g1 -->|no| b4[docker push to ECR]
  b4 --> g2{Gate 2: ECR scan on push<br/>any HIGH or CRITICAL?}
  g2 -->|yes| stop2[Fail the pipeline run]
  g2 -->|no| done[Success: imageDetail.json artifact]
```

**Supply chain through CodeArtifact.** Builds never reach the public registries directly. pip
asks the CodeArtifact repository, which serves cached packages or fetches them through its npm
and PyPI store repositories and keeps a copy. Every dependency version a build used stays
recorded in CodeArtifact, and builds keep working if a package disappears upstream. The
CodeArtifact token is short-lived (15 minutes) and goes into the Docker build as a BuildKit
secret, so it never ends up in an image layer.

**Immutability.** Images are tagged with the first 12 characters of the commit ID, and the ECR
repository rejects overwriting a tag, so each commit maps to exactly one image.

**The vulnerability gate.** The brief says the build must fail on High or Critical findings.
Two gates enforce it, and the threshold is written into `buildspec.yml`, not a variable, so a
build can't be started with it relaxed:

1. **Trivy, before the push.** A vulnerable image never reaches ECR, so no vulnerable immutable
   tag is created.
2. **ECR scan on push, after the push.** This is the brief's "Image Scanning", read back and
   turned into a gate. If it fails, the run fails, so nothing downstream should use that tag.

Every block in the buildspec runs with `set -euo pipefail`, so a failure anywhere in a block,
such as a checksum mismatch or a failed AWS call, fails the build instead of being ignored.

**What the build role can do.** It is limited to this pipeline's resources: its own log group
and artifact bucket, push and scan reads on the one ECR repository, and token and read access
on the one CodeArtifact domain and repository. The one `*` is `ecr:GetAuthorizationToken`,
which AWS doesn't allow to be scoped. Both service roles' trust policies carry an
`aws:SourceAccount` condition.

## Part 2: cross-region disaster recovery

```mermaid
sequenceDiagram
  participant B as AWS Backup (us-east-1)
  participant P as RDS primary (us-east-1)
  participant V as DR vault (us-west-2)
  participant R as Restored RDS (us-west-2)
  Note over B,P: Daily at 03:00 UTC
  B->>P: Back up resources tagged Backup = fincorp-lab-daily-dr
  B->>V: Copy the recovery point to us-west-2
  Note over P: Drill: delete the primary (T0)
  V->>R: Restore into the pre-built subnet group and security group
  Note over R: Available (T1). RTO = T1 - T0, target under 30 minutes
```

- **What gets backed up.** The backup plan selects resources by the tag
  `Backup = <project_name>-daily-dr`, which only the primary database carries. The project name
  in the value stops the plan from picking up anyone else's resources in the shared account.
- **The copy.** The plan's daily rule copies each recovery point to a vault in us-west-2. Both
  the backups and their copies are tagged with `Project` and `CostCenter`.
- **Ready ahead of time.** A restore needs somewhere to land, so us-west-2 already has a VPC, a
  DB subnet group and a security group (`terraform/modules/dr-target`). That keeps the drill to one
  restore call plus waiting for the instance, inside the 30-minute target.
- **The drill.** [`docs/dr-drill-runbook.md`](docs/dr-drill-runbook.md) walks it step by step:
  get a backup copied (scheduled, or on demand with an explicit copy job), confirm the copy in
  us-west-2, turn off deletion protection deliberately, delete the primary (T0), restore from
  the copy, wait for it to be available (T1), tag the restored instance, and clean up. It lists
  the evidence to capture at each step for the walkthrough.

## Security and the shared account

The AWS account is a shared sandbox, so the design keeps this project's blast radius small:

- **Private by default.** Both VPCs have private subnets only, with **no internet gateway and no
  NAT gateway**. Nothing needs outbound internet: RDS doesn't, and CodeBuild runs outside the
  VPC. A NAT gateway would also be a standing monthly charge. Each VPC's default security group
  is emptied.
- **Database.** Storage encryption on and public access off, both hardcoded. The master password
  is generated and kept in Secrets Manager. Ingress is limited to the VPC's own CIDR, and any
  `/0` is rejected. Deletion protection is on by default.
- **Security-critical settings are hardcoded**, not variables: ECR tag immutability, RDS
  encryption and privacy, and the `HIGH,CRITICAL` gate threshold.
- **Everything is tagged** with `Project` and `CostCenter`. Recovery points get the tags
  explicitly, because AWS Backup creates them, not Terraform.
- **Destructive steps are tag-scoped.** Every delete in the runbook names one exact resource and
  runs only if that resource's `Project` tag matches this project.
- **Names carry the project prefix**, which avoids clashes with other teams' IAM roles and other
  account-wide names.

## Repository layout

```text
.
├── README.md
├── .github/workflows/
│   └── terraform.yml              CI: terraform fmt -check and validate on every pull request
├── app/                           Flask service the pipeline builds (Dockerfile, requirements.txt)
├── docs/
│   ├── dr-drill-runbook.md        the DR drill, step by step, with evidence to capture
│   └── diagrams/                  architecture diagram as code (architecture.py) and its PNG
└── terraform/                     all infrastructure; run Terraform from here
    ├── main.tf                    module calls (no resources), plus a check that the regions differ
    ├── providers.tf               default provider (primary) and aws.dr (DR), both with default_tags
    ├── variables.tf               root inputs
    ├── outputs.tf                 outputs, including everything the DR drill needs
    ├── versions.tf                Terraform >= 1.5, AWS provider ~> 5.0
    ├── .terraform.lock.hcl        provider versions and checksums, committed so every run matches
    ├── terraform.tfvars.example   every input with example values
    └── modules/
        ├── vpc/                   VPC, two private subnets, local-only route table
        ├── ecr/                   immutable, scan-on-push repository with a lifecycle policy
        ├── codeartifact/          domain, npm and PyPI stores, the repository builds read from
        ├── pipeline/              CodePipeline, CodeBuild, buildspec.yml with both gates
        ├── rds/                   encrypted, private PostgreSQL
        ├── backup-dr/             vault, daily plan with cross-region copy, IAM role, tag selection
        └── dr-target/             DR vault, DB subnet group and security group in us-west-2
```

| Module | Region | Purpose |
|---|---|---|
| `vpc` | both | Private network for the database (called twice) |
| `ecr` | us-east-1 | Where the pipeline pushes images |
| `codeartifact` | us-east-1 | Dependency proxy and cache for npm and pip |
| `pipeline` | us-east-1 | Build, both vulnerability gates, push |
| `rds` | us-east-1 | The primary database |
| `backup-dr` | us-east-1 | Daily backups and the copy to us-west-2 |
| `dr-target` | us-west-2 | Receives the copies; where a restore lands |

Each module has its own README with inputs and outputs.

## Deploying

Nothing below has been run yet. Every step that calls AWS is the repo owner's to approve.

### Prerequisites

- Terraform 1.5 or newer, and the AWS CLI v2.
- Credentials for the lab account. An IAM Identity Center (SSO) profile is the safest: it signs
  in through the browser and stores no long-lived keys. Example `~/.aws/config`:

  ```ini
  [sso-session lab]
  sso_start_url = <your SSO start URL>
  sso_region = <your SSO region>
  sso_registration_scopes = sso:account:access

  [profile fincorp-lab]
  sso_session = lab
  sso_account_id = <account ID>
  sso_role_name = <role name>
  region = us-east-1
  ```

  Then `aws sso login --profile fincorp-lab` and `export AWS_PROFILE=fincorp-lab`.

### Steps

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # set cost_center; the rest match the brief
terraform init                                 # uses the committed .terraform.lock.hcl
terraform plan -out=tfplan                     # read it: it should only create resources
terraform apply tfplan
```

After the apply:

1. **Activate the GitHub connection.** AWS creates it as `PENDING`. In the console, go to
   Developer Tools → Settings → Connections → `<project>-github` and authorize it for the repo.
   Its ARN is the `github_connection_arn` output.
2. **Release the pipeline** once, or push a commit. Watch both gates in the CodeBuild log
   (`/aws/codebuild/<project>`).
3. **Run the DR drill** with [`docs/dr-drill-runbook.md`](docs/dr-drill-runbook.md).

Terraform state is local (no remote backend is configured), in `terraform/terraform.tfstate`.
Keep it safe: it is the only record of what was created. For anything longer-lived than a lab, add an S3 backend.

## Configuration

All inputs are in [`terraform/terraform.tfvars.example`](terraform/terraform.tfvars.example). The main ones:

| Variable | Default | Notes |
|---|---|---|
| `project_name` | `fincorp-lab` | `Project` tag and name prefix |
| `cost_center` | none (required) | `CostCenter` tag |
| `primary_region` / `dr_region` | `us-east-1` / `us-west-2` | Fixed by the brief; a `check` warns if they're equal |
| `primary_vpc_cidr` / `dr_vpc_cidr` | `10.40.0.0/16` / `10.41.0.0/16` | Kept distinct so they could be peered later |
| `pipeline_source_repository` / `pipeline_source_branch` | `himbaza-ed/finCorp-lab` / `main` | What the pipeline builds |
| `rds_instance_class` | `db.t3.micro` | |
| `rds_multi_az` | `false` | Cost; the brief's DR is cross-region, not Multi-AZ |
| `rds_deletion_protection` | `true` | Set `false` only for the drill, then back |
| `backup_schedule` | `cron(0 3 * * ? *)` | Daily, UTC |
| `backup_retention_days` / `backup_copy_retention_days` | `35` / `35` | Primary vault / DR vault |

The outputs include the ECR URL, CodeArtifact endpoints, pipeline name and GitHub connection ARN,
the primary database's identifier, ARN and endpoint, and everything the drill needs: both vault
ARNs, the backup role, and the DR subnet group and security group.

## Tearing down

`terraform destroy` will stop on purpose at the things that protect data:

- **Backup vaults** can't be deleted while they hold recovery points. They expire by retention,
  or can be deleted from the vault first.
- **The ECR repository and the pipeline's artifact bucket** refuse to delete while they hold
  images or objects (`force_delete` and `force_destroy` default to `false`).
- **The primary database** has deletion protection on and takes a final snapshot unless told not to.
- **A database restored during the drill** is outside Terraform. The runbook's Phase 5 deletes it.

## Known limitations

- **Not deployed.** No `plan`, `apply` or AWS call has been run, so nothing is proven against AWS
  yet. The least certain step is the restore metadata in the runbook (Phase 3.1), which says to
  check `restore-metadata.json` before restoring.
- **The first build may fail on purpose.** `app/requirements.txt` and the default Trivy version
  are pinned to older releases. If newer High or Critical CVEs exist, the gate fails the build,
  as the brief requires; bump the pins to fix it.
- **Re-running the pipeline on an already-pushed commit fails early**, because image tags are
  immutable. Push a new commit instead.
- **Local Terraform state.** See [Deploying](#deploying).
- **No way into the VPCs.** Nothing can connect to the databases from outside, so showing a row
  surviving the restore needs a shell inside the VPC. The runbook describes an optional way.
