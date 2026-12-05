# codeartifact

AWS CodeArtifact as the upstream proxy for npm and pip, as the FinCorp brief requires.

Builds never reach the public registries directly. They resolve every dependency through
one CodeArtifact repository, which fetches anything it does not already hold from the public
registries and keeps a copy. That gives FinCorp an auditable record of every package version
a build consumed, and builds that keep working if a package is pulled from the public registry.

```text
                      ┌──────────────────────────┐
 npm / pip  ────────► │ <repository_name>         │  (builds consume this)
                      └──────┬──────────────┬─────┘
                       upstream        upstream
                      ┌──────▼─────┐  ┌─────▼──────┐
                      │ *-npm-store│  │*-pypi-store│
                      └──────┬─────┘  └─────┬──────┘
                     public:npmjs      public:pypi
```

A CodeArtifact repository can hold only one external connection, so each public registry
gets its own store repository.

## Usage

```hcl
module "codeartifact" {
  source = "./modules/codeartifact"

  domain_name     = "fincorp"
  repository_name = "fincorp"

  tags = {
    Component = "artifact-pipeline"
  }
}
```

Using it from a shell or a build (12-hour token by default; the pipeline module asks for 15 minutes):

```sh
# pip
aws codeartifact login --tool pip --domain fincorp --domain-owner <account-id> --repository fincorp

# npm
aws codeartifact login --tool npm --domain fincorp --domain-owner <account-id> --repository fincorp
```

## Access

The module attaches no domain or repository policy, so only IAM principals in the owning
account that hold CodeArtifact permissions can use it. A consumer needs:

- `codeartifact:GetAuthorizationToken` on the domain (`domain_arn`)
- `sts:GetServiceBearerToken` with condition `sts:AWSServiceName = codeartifact.amazonaws.com`
- `codeartifact:GetRepositoryEndpoint` and `codeartifact:ReadFromRepository` on the repository (`repository_arn`)

The `pipeline` module grants exactly these to its CodeBuild role.

## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:---:|
| `domain_name` | CodeArtifact domain name (lowercase, starts with a letter) | `string` | n/a | yes |
| `repository_name` | Repository builds consume; store repos are named after it | `string` | `"fincorp"` | no |
| `kms_key_arn` | Customer managed KMS key for the domain; null uses the AWS managed key | `string` | `null` | no |
| `tags` | Tags for every taggable resource, on top of provider `default_tags` | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|---|---|
| `domain_name` | Domain name |
| `domain_owner` | Account ID that owns the domain |
| `domain_arn` | Domain ARN, for `GetAuthorizationToken` policies |
| `repository_name` | Repository builds consume |
| `repository_arn` | Repository ARN, for read policies |
| `npm_endpoint` | npm registry endpoint |
| `pypi_endpoint` | PyPI endpoint (append `simple/` for pip) |

## Notes

- Deleting the domain deletes every cached package in it. There is no deletion protection on
  CodeArtifact domains, so treat `terraform destroy` on this module with care.
- `npm_endpoint` and `pypi_endpoint` come from data sources that call the CodeArtifact API at
  plan time, after the repository exists.
