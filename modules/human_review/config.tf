#------------------------------------------------------------------------------
# Access config: trusted issuers and allowlists, read by the API at cold start.
# Managed here (not ignore_changes) so the sfn-shim role and issuer URLs stay
# in sync; edit the variables rather than the parameter.
#------------------------------------------------------------------------------

locals {
  access_config = jsonencode({
    issuers = [
      {
        name       = "aws-sts"
        kind       = "machine"
        issuer     = var.sts_issuer_url
        audience   = "human-review"
        algorithms = ["ES384"]
      },
      {
        name       = "auth-service"
        kind       = "human"
        issuer     = "https://cognito-idp.${local.region}.amazonaws.com/${data.aws_ssm_parameter.cognito_user_pool_id.value}"
        audience   = data.aws_ssm_parameter.cognito_client_id.value
        algorithms = ["RS256"]
        token_use  = "id"
      },
    ]
    allowed_machine_principals = concat([aws_iam_role.sfn_shim.arn], var.allowed_machine_principals)
    allowed_human_emails       = var.allowed_human_emails
  })
}

resource "aws_ssm_parameter" "access_config" {
  name  = "${local.output_prefix}/access_config"
  type  = "SecureString"
  value = local.access_config

  tags = local.tags
}
