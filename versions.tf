terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Configure the real values in backend.hcl, then run:
  # terraform init -backend-config=backend.hcl
  backend "s3" {}
}

provider "aws" {
  alias   = "account_a"
  region  = var.aws_region
  profile = var.account_a_profile
}

provider "aws" {
  alias   = "account_b"
  region  = var.aws_region
  profile = var.account_b_profile
}
