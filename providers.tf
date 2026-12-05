# Primary region: the live database, the artifact pipeline and the backup plan.
provider "aws" {
  region = var.primary_region

  default_tags {
    tags = {
      Project    = var.project_name
      CostCenter = var.cost_center
    }
  }
}

# DR region: the copied backups and the network a restore lands in.
provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = {
      Project    = var.project_name
      CostCenter = var.cost_center
    }
  }
}
