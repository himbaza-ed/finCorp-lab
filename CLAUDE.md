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

**Not built yet — the brief requires all of these:**

- **Root wiring**: no module calls yet. Needs an aliased provider for the DR region and a
  second `aws_backup_vault` there to supply `destination_vault_arn`.
- **The DR drill**: deploy to us-east-1, copy backups to us-west-2, delete the primary,
  restore in the second region. This is a runbook and evidence, not Terraform.

Note: `modules/rds` defaults `deletion_protection` to true. The DR drill requires deleting
the primary on purpose, so that must be turned off deliberately when the time comes.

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
- The repo root holds only `providers.tf`, `variables.tf`, `versions.tf` and module calls.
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
