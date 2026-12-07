# finCorp-lab

The "Immutable and Indestructible" pipeline. FinCorp needs a secure, auditable software
supply chain and a disaster recovery plan that restores its critical database in another
region within 30 minutes.

Brief: <https://github.com/AmaliTech-Training-Academy/DevOps-Labs/blob/main/Artifact%20management/FinCorp.md>

## State of this repo

**Built:**

- `modules/ecr/` — ECR repository, `IMMUTABLE` tags, scan-on-push, lifecycle policy
- `modules/rds/` — primary database; encrypted, not publicly accessible, master password
  managed in Secrets Manager, ingress restricted (rejects any `/0`)
- `modules/backup-dr/` — AWS Backup vault, daily plan, cross-region copy action, IAM role,
  tag-based selection. Takes `destination_vault_arn` as an input; does not create the DR vault.
- `modules/codeartifact/` — domain, `*-npm-store` (public:npmjs) and `*-pypi-store` (public:pypi)
  proxy repositories, and the repository builds consume, with both stores as upstreams.
- `modules/pipeline/` — CodePipeline (V2) with a GitHub CodeStar connection source and a
  CodeBuild project (`buildspec.yml`). Pulls pip dependencies through CodeArtifact, and
  **fails the build on High/Critical vulnerabilities** at two gates: Trivy before push, and
  ECR scan-on-push findings after push. The `HIGH,CRITICAL` threshold is hardcoded in the
  buildspec. The GitHub connection starts `PENDING` and must be activated once in the console.
- `app/` — minimal Flask service the pipeline builds (Dockerfile, requirements.txt).
- `modules/vpc/` — one VPC, two private subnets in two AZs, one route table (local route
  only), default security group emptied. **No NAT gateway and no internet gateway, on
  purpose**: nothing needs egress (RDS doesn't; CodeBuild runs outside the VPC), and a NAT
  gateway is a standing monthly charge on a shared account.
- `modules/dr-target/` — the DR-region landing zone: the destination `aws_backup_vault`
  (supplies backup-dr's `destination_vault_arn`), a DB subnet group and a security group
  for the restored database. Pre-built so the drill is one restore call, inside 30 minutes.
- **Root wiring** (`providers.tf`, `main.tf`, `variables.tf`, `outputs.tf`):
  - Two providers: default for `primary_region` (us-east-1) and `aws.dr` for `dr_region` (us-west-2).
  - Primary: `vpc`, `ecr`, `codeartifact`, `rds`, `pipeline`, `backup_dr`.
  - DR (`providers = { aws = aws.dr }`): `vpc_dr` and `dr_target`.
  - RDS carries the tag `Backup = <project_name>-daily-dr`, which is what backup-dr selects
    on. The value includes the project name so the plan can't select other teams' resources.
  - RDS ingress is limited to the primary VPC's CIDR; the DR security group to the DR VPC's CIDR.
  - CodeBuild stays out of the VPC (the pipeline module has no `vpc_config`).
  - `rds_multi_az` defaults to false at the root (cost); cross-region DR doesn't depend on it.
  - Outputs include everything the drill needs: DR vault name, subnet group, security
    group, backup role ARN.

- `docs/dr-drill-runbook.md` — the DR drill, step by step: on-demand backup and copy (or the
  scheduled one), confirm the copy in us-west-2, delete the primary (T0), restore from the copy
  with the pre-built subnet group and security group, available (T1, RTO = T1 − T0 < 30 min),
  tag the restored instance, and clean up. Every delete is guarded by a `Project` tag check.

- `docs/diagrams/architecture.py` — the architecture diagram as code (Python `diagrams`, official
  AWS icons), rendered to `docs/diagrams/architecture.png` and shown in the README. Regenerate it
  when the architecture changes: `uv run --no-project --python 3.12 --with diagrams python
  docs/diagrams/architecture.py` (needs Graphviz on `PATH`).
- `README.md` — the project's entry point: how each brief requirement is met, architecture and
  flow diagrams (Mermaid), security notes, layout, how to deploy, configuration, teardown and
  known limitations.

**Not done yet — the brief requires this:**

- The submission is currently **code only**: by the repo owner's decision (2026-12-06), nothing
  has been deployed yet.
- **Running the drill and capturing the evidence** for the documentation and live walkthrough.
  It needs `terraform apply` and real AWS calls, so it is the repo owner's to run. The runbook's
  restore-metadata step (`get-recovery-point-restore-metadata` + `jq`) has not been exercised
  against AWS yet; check `restore-metadata.json` before starting the restore.

Note: `rds_deletion_protection` defaults to true. The DR drill requires deleting the primary
on purpose, so set it to false deliberately for the drill, then back to true.

Note: a `check` block in root `main.tf` warns at plan time if `dr_region` equals
`primary_region`. It warns rather than fails: cross-variable validation needs Terraform 1.9
and the repo allows 1.5. Keep them different.

Note: the root passes `Project`/`CostCenter` to `backup_dr` as `tags`, which the module sets
as `recovery_point_tags`. Recovery points are created by AWS Backup, so `default_tags`
never reach them.

## The three labs

This repo is one of three AmaliTech DevOps labs, all owned by `himbaza-ed`, all Terraform with modules:

| Repo | Lab |
|---|---|
| `finCorp-lab` | Immutable artifact pipeline + cross-region DR |
| `tech-stream-lab` | Self-healing monitoring and remediation |
| `the-Cost-Detective-audit-lab` | FinOps audit and cost controls |

The briefs are public and are the **source of truth**:
<https://github.com/AmaliTech-Training-Academy/DevOps-Labs>

**Read this repo's brief before building anything.** Do not build from a paraphrase or a
summary in a prompt. A previous orchestration run built three modules from a prompt-author's
description instead of the brief, and missed requirements the brief states explicitly.

## AWS

- The account is a **shared sandbox that also holds other people's services.**
- Every resource carries `Project` and `CostCenter` tags via `default_tags` in the root `providers.tf`.
- Anything destructive must be **scoped by tag**. Never delete, stop, or modify resources
  broadly, and never act on untagged resources or resources tagged for another project.
- Never run `terraform plan`, `terraform apply`, or any AWS API call without explicit
  approval from the repo owner in the current conversation.

## Terraform conventions

- Modules live under `modules/<name>/`, each self-contained:
  `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`.
- The `terraform {}` block goes in `versions.tf`, never in `main.tf`.
- `required_version >= 1.5`, AWS provider `~> 5.0`.
- The repo root holds only `providers.tf`, `variables.tf`, `versions.tf`, `outputs.tf` and
  `main.tf`, which contains module calls, locals and `check` blocks, no resource blocks.
- `*.tfvars` is gitignored; `terraform.tfvars.example` is committed and documents the inputs.
- Prefer hardcoding a security-critical setting over exposing it as a variable someone can
  set wrong (for example `storage_encrypted`, `publicly_accessible`, ECR tag immutability).
- `.gitattributes` enforces LF endings. Do not commit line-ending-only changes.

## Working in parallel

When work is split across multiple agents (Orca orchestration):

- **Each worker owns exactly one directory.** It must not touch root `.tf` files, the README,
  or another worker's module. This is what lets the branches merge without conflicts.
- **Never run `terraform init` in parallel.** `TF_PLUGIN_CACHE_DIR` is shared and is not
  concurrency-safe. Run `fmt` and `validate` serially, after merging.
- Deterministic checks (`terraform fmt -check`, `terraform validate`) belong in CI, not in a
  scheduled agent run. They need no judgment and an agent only adds non-determinism.

## Commits

- Commit as the repo owner only.
- **No `Co-Authored-By` trailer, no "Generated with Claude Code" line, no AI attribution anywhere** —
  not in commit messages, PR descriptions, or file headers.
