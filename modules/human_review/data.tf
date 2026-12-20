locals {
  core_output_prefix = "/${var.namespace}/${var.env}/core"
  auth_output_prefix = "/${var.namespace}/${var.env}/auth"

  private_subnets = split(",", data.aws_ssm_parameter.private_subnets.value)
}

# Core management
data "aws_ssm_parameter" "logs_s3_bucket_name" {
  name = "${local.core_output_prefix}/logs_s3_bucket_name"
}

# Network
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.core_output_prefix}/vpc_id"
}
data "aws_ssm_parameter" "private_subnets" {
  name = "${local.core_output_prefix}/private_subnets"
}

# CI/CD
data "aws_ssm_parameter" "code_pipeline_s3_bucket_name" {
  name = "${local.core_output_prefix}/code_pipeline_s3_bucket_name"
}

# Events
data "aws_ssm_parameter" "event_bus_name" {
  name = "${local.core_output_prefix}/event_bus_name"
}
data "aws_ssm_parameter" "event_bus_arn" {
  name = "${local.core_output_prefix}/event_bus_arn"
}

# Cognito (auth-service issues the human ID tokens)
data "aws_ssm_parameter" "cognito_user_pool_id" {
  name = "${local.core_output_prefix}/cognito/user_pool_id"
}
data "aws_ssm_parameter" "cognito_client_id" {
  name = "${local.core_output_prefix}/cognito/client_id"
}

# auth
data "aws_ssm_parameter" "auth_domain_name" {
  name = "${local.auth_output_prefix}/domain_name"
}
