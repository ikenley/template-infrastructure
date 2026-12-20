# ------------------------------------------------------------------------------
# HumanReview: a minimal manual-approval service for Step Functions and agents.
# https://github.com/ikenley/human-review
#
# - CloudFront: /api/* -> API Gateway -> API Lambda (Docker image, Express)
#               default -> S3 React SPA
# - Expire Lambda (same image), invoked by one-time EventBridge Scheduler
#   schedules that the API creates per review
# - sfn-shim Lambda (its own image) for Step Functions .waitForTaskToken
# - DynamoDB table, SSM access config, alarms, CodeBuild
# ------------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  id            = "${var.namespace}-${var.env}-human-review"
  output_prefix = "/${var.namespace}/${var.env}/human-review"

  public_base_url = "https://${var.domain_name}"
  api_url         = "${local.public_base_url}/api"

  tags = merge(var.tags, {
    Terraform   = true
    Environment = var.env
    Namespace   = var.namespace
    is_prod     = var.is_prod
  })
}
