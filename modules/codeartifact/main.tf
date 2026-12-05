################################################################################
# Domain
################################################################################

resource "aws_codeartifact_domain" "this" {
  domain         = var.domain_name
  encryption_key = var.kms_key_arn

  tags = var.tags
}

################################################################################
# Upstream proxy repositories
#
# A CodeArtifact repository can hold only one external connection, so npm and
# PyPI each get their own "store" repository that proxies the public registry.
################################################################################

resource "aws_codeartifact_repository" "npm_store" {
  repository   = "${var.repository_name}-npm-store"
  description  = "Proxy and cache of the public npm registry."
  domain       = aws_codeartifact_domain.this.domain
  domain_owner = aws_codeartifact_domain.this.owner

  external_connections {
    external_connection_name = "public:npmjs"
  }

  tags = var.tags
}

resource "aws_codeartifact_repository" "pypi_store" {
  repository   = "${var.repository_name}-pypi-store"
  description  = "Proxy and cache of the public PyPI registry."
  domain       = aws_codeartifact_domain.this.domain
  domain_owner = aws_codeartifact_domain.this.owner

  external_connections {
    external_connection_name = "public:pypi"
  }

  tags = var.tags
}

################################################################################
# Repository that builds consume
#
# Builds point npm and pip at this one repository. Packages not already cached
# are fetched through the upstream store repositories and retained, so every
# dependency a build used stays auditable in CodeArtifact.
################################################################################

resource "aws_codeartifact_repository" "this" {
  repository   = var.repository_name
  description  = "Repository consumed by builds; resolves npm and PyPI packages through the store repositories."
  domain       = aws_codeartifact_domain.this.domain
  domain_owner = aws_codeartifact_domain.this.owner

  upstream {
    repository_name = aws_codeartifact_repository.npm_store.repository
  }

  upstream {
    repository_name = aws_codeartifact_repository.pypi_store.repository
  }

  tags = var.tags
}

data "aws_codeartifact_repository_endpoint" "npm" {
  domain       = aws_codeartifact_domain.this.domain
  domain_owner = aws_codeartifact_domain.this.owner
  repository   = aws_codeartifact_repository.this.repository
  format       = "npm"
}

data "aws_codeartifact_repository_endpoint" "pypi" {
  domain       = aws_codeartifact_domain.this.domain
  domain_owner = aws_codeartifact_domain.this.owner
  repository   = aws_codeartifact_repository.this.repository
  format       = "pypi"
}
