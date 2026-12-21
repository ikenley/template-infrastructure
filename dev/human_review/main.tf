# ------------------------------------------------------------------------------
# HumanReview: manual approval for Step Functions and agentic workflows.
# https://github.com/ikenley/human-review
# ------------------------------------------------------------------------------

terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.33.0"
    }
  }

  backend "s3" {
    profile = "terraform-dev"
    region  = "us-east-1"
    bucket  = "924586450630-terraform-state"
    key     = "human_review/terraform.tfstate.json"
  }
}

provider "aws" {
  region  = "us-east-1"
  profile = "terraform-dev"
}

# ------------------------------------------------------------------------------
# Resources
# ------------------------------------------------------------------------------

module "human_review" {
  source = "../../modules/human_review"

  namespace = "ik"
  env       = "dev"
  is_prod   = false

  git_repo   = "ikenley/human-review"
  git_branch = "main"

  parent_domain_name = "ikenley.com"
  domain_name        = "review.ikenley.com"

  from_email_address = "review@ikenley.com"
  ses_identity       = "ikenley.com"

  # aws iam get-outbound-web-identity-federation-info
  sts_issuer_url = "https://a1d7c1f0-07ca-4ec8-ae10-8364068d9c5a.tokens.sts.global.api.aws"

  allowed_machine_principals = []
  allowed_human_emails       = ["ikenley6@gmail.com"]

  alarm_emails = ["ikenley6@gmail.com"]

  create_smoke_test = true
}

output "api_url" {
  value = module.human_review.api_url
}

output "sfn_shim_function_arn" {
  value = module.human_review.sfn_shim_function_arn
}

output "ecr_repository_urls" {
  value = module.human_review.ecr_repository_urls
}

output "smoke_test_state_machine_arn" {
  value = module.human_review.smoke_test_state_machine_arn
}
