# ------------------------------------------------------------------------------
# Outputs, also published to SSM for consumers (state machines, agents)
# ------------------------------------------------------------------------------

resource "aws_ssm_parameter" "api_url" {
  name  = "${local.output_prefix}/api_url"
  type  = "String"
  value = local.api_url

  tags = local.tags
}

output "api_url" {
  value = local.api_url
}

resource "aws_ssm_parameter" "sfn_shim_function_arn" {
  name  = "${local.output_prefix}/sfn_shim_function_arn"
  type  = "String"
  value = aws_lambda_function.sfn_shim.arn

  tags = local.tags
}

output "sfn_shim_function_arn" {
  description = "State machines invoke this with lambda:invoke.waitForTaskToken"
  value       = aws_lambda_function.sfn_shim.arn
}

output "sfn_shim_role_arn" {
  value = aws_iam_role.sfn_shim.arn
}

output "access_config_ssm_param_name" {
  value = aws_ssm_parameter.access_config.name
}

output "review_table_name" {
  value = aws_dynamodb_table.review.name
}

output "ecr_repository_urls" {
  value = {
    api      = aws_ecr_repository.api.repository_url
    sfn-shim = aws_ecr_repository.sfn_shim.repository_url
  }
}

output "codebuild_project_name" {
  value = aws_codebuild_project.codebuild_main.name
}
