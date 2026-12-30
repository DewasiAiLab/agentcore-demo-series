terraform {
  required_version = ">= 1.6"

  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.0" }
    random  = { source = "hashicorp/random", version = "~> 3.0" }
    null    = { source = "hashicorp/null", version = "~> 3.0" }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "agentcore-demo-series"
      Session   = "03-gateway"
      Episode   = "01-postgres-rds"
      ManagedBy = "Terraform"
    }
  }
}
