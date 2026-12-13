provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.ten_du_an
      ManagedBy = "Terraform"
    }
  }
}
