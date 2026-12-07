# pipeline

The FinCorp artifact pipeline: **GitHub → CodePipeline → CodeBuild → ECR**, with every
dependency pulled through CodeArtifact and the build **failing on High or Critical
vulnerabilities**, as the brief requires.

```text
 GitHub push ──► Source (CodeStar connection)
                    │  commit ID
                    ▼
                 Build (CodeBuild, buildspec.yml)
                    1. docker build   pip deps via CodeArtifact (BuildKit secret)
                    2. Gate 1         Trivy: any HIGH/CRITICAL → build fails, nothing pushed
                    3. docker push    ECR, tag = first 12 chars of the commit ID (immutable)
                    4. Gate 2         ECR scan-on-push: any HIGH/CRITICAL → build fails
                    5. imageDetail.json artifact
```

## The build gate

The brief says the build *must fail* if High or Critical vulnerabilities are found. The
threshold `HIGH,CRITICAL` is fixed in `buildspec.yml`, not a variable, so nobody can relax
it by mistake.

- **Gate 1 runs before the push.** Trivy scans the local image (OS packages and Python
  dependencies). A failing image never reaches ECR, so no vulnerable immutable tag is created.
  Trivy is downloaded at a pinned version (`trivy_version`) and checked against the release's
  published SHA256 checksums.
- **Gate 2 runs after the push.** The build waits for ECR's scan-on-push result and fails if
  it reports any High or Critical finding. This is the "Image Scanning" the brief asks for,
  turned from a report into a gate. If Gate 2 fails, the image is in ECR but the pipeline run
  is marked failed, so nothing downstream should consume that tag.

Both results are in the CodeBuild log (`log_group_name`), which is the evidence for the walkthrough.

## Immutability

Images are tagged with the commit ID and the ECR repository has `IMMUTABLE` tags, so each
commit maps to exactly one image. Re-running the pipeline on a commit that was already
pushed fails early with a clear message; push a new commit to build again.

## Usage

```hcl
module "pipeline" {
  source = "./modules/pipeline"

  name              = "fincorp-pipeline"
  source_repository = "himbaza-ed/finCorp-lab"
  source_branch     = "main"
  app_path          = "app"

  ecr_repository_url = module.ecr.repository_url
  ecr_repository_arn = module.ecr.repository_arn

  codeartifact_domain_name     = module.codeartifact.domain_name
  codeartifact_domain_owner    = module.codeartifact.domain_owner
  codeartifact_domain_arn      = module.codeartifact.domain_arn
  codeartifact_repository_name = module.codeartifact.repository_name
  codeartifact_repository_arn  = module.codeartifact.repository_arn

  tags = {
    Component = "artifact-pipeline"
  }
}
```

## One manual step: activate the GitHub connection

AWS creates CodeStar connections in `PENDING` state, and only a person can complete the
GitHub authorization. After the first apply:

1. Console → Developer Tools → Settings → Connections → `<name>-github`.
2. **Update pending connection**, authorize the AWS Connector for GitHub app for the
   repository, and confirm the status is `Available`.
3. Release the pipeline once (or push a commit).

Until then the Source stage fails with a connection error.

## What the build role can do

Least privilege, scoped to this pipeline's resources:

| Permission | Scope |
|---|---|
| Write logs | this project's log group only |
| Read/write artifacts | this pipeline's artifact bucket only |
| `ecr:GetAuthorizationToken` | `*` (the action has no resource-level permissions) |
| Push, describe, read scan findings | the one ECR repository passed in |
| `codeartifact:GetAuthorizationToken` | the one domain passed in |
| `sts:GetServiceBearerToken` | only for `codeartifact.amazonaws.com` |
| Read packages | the one CodeArtifact repository passed in |

Both service roles' trust policies carry an `aws:SourceAccount` condition.

## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:---:|
| `name` | Pipeline name; prefixes the project, roles, log group, connection and bucket (2-24 chars) | `string` | n/a | yes |
| `source_repository` | GitHub repository as `<owner>/<repo>` | `string` | n/a | yes |
| `source_branch` | Branch that triggers the pipeline | `string` | `"main"` | no |
| `app_path` | Directory holding the Dockerfile and build context | `string` | `"app"` | no |
| `ecr_repository_url` | ECR repository URL (`module.ecr.repository_url`) | `string` | n/a | yes |
| `ecr_repository_arn` | ECR repository ARN (`module.ecr.repository_arn`) | `string` | n/a | yes |
| `codeartifact_domain_name` | CodeArtifact domain | `string` | n/a | yes |
| `codeartifact_domain_owner` | Account that owns the domain | `string` | n/a | yes |
| `codeartifact_domain_arn` | Domain ARN | `string` | n/a | yes |
| `codeartifact_repository_name` | Repository the build reads from | `string` | n/a | yes |
| `codeartifact_repository_arn` | Repository ARN | `string` | n/a | yes |
| `trivy_version` | Pinned Trivy release for Gate 1 | `string` | `"0.56.2"` | no |
| `build_compute_type` | CodeBuild compute type | `string` | `"BUILD_GENERAL1_SMALL"` | no |
| `build_timeout_minutes` | Build timeout (5-480) | `number` | `30` | no |
| `log_retention_days` | CloudWatch log retention | `number` | `30` | no |
| `artifact_retention_days` | Days to keep pipeline artifacts | `number` | `30` | no |
| `artifact_bucket_force_destroy` | Let destroy delete a non-empty artifact bucket | `bool` | `false` | no |
| `tags` | Tags for every taggable resource, on top of provider `default_tags` | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|---|---|
| `pipeline_name` | CodePipeline name |
| `pipeline_arn` | CodePipeline ARN |
| `codebuild_project_name` | CodeBuild project name |
| `codebuild_role_arn` | CodeBuild service role ARN |
| `github_connection_arn` | GitHub connection ARN |
| `github_connection_status` | `PENDING` until activated in the console |
| `artifact_bucket_name` | Artifact bucket name |
| `log_group_name` | Build log group (holds both gate results) |

## Notes

- The build runs Docker, so the CodeBuild project uses `privileged_mode = true`.
- The base image comes from `public.ecr.aws` to avoid Docker Hub's anonymous pull limits.
- If the account turns on Amazon Inspector enhanced scanning at the registry level, ECR
  reports Inspector findings instead of basic scan results. Gate 2 reads the same
  `findingSeverityCounts` either way.
