# ------------------------------------------------------------------------------
# API Lambda (Express behind API Gateway). The expire Lambda runs the same
# image and shares these env vars, because both load the same config module.
# ------------------------------------------------------------------------------

locals {
  expire_function_name = "${local.id}-expire"
  # Built from the name: referencing the function would make its own env vars
  # depend on itself.
  expire_function_arn = "arn:aws:lambda:${local.region}:${local.account_id}:function:${local.expire_function_name}"

  lambda_env_vars = {
    APP_ENV            = var.env
    NODE_ENV           = "production"
    BASE_DOMAIN        = var.parent_domain_name
    EVENT_BUS_NAME     = data.aws_ssm_parameter.event_bus_name.value
    FROM_EMAIL_ADDRESS = var.from_email_address
    PUBLIC_BASE_URL    = local.public_base_url
    REVIEW_TABLE_NAME  = aws_dynamodb_table.review.name

    SCHEDULER_GROUP_NAME = aws_scheduler_schedule_group.expire.name
    SCHEDULER_TARGET_ARN = local.expire_function_arn
    SCHEDULER_ROLE_ARN   = aws_iam_role.scheduler.arn
    SCHEDULER_DLQ_ARN    = aws_sqs_queue.expire_dlq.arn

    # Only used by the API Lambda
    CONFIG_SSM_PARAM_NAME = aws_ssm_parameter.access_config.name
    # The API reads the access config once per cold start. Changing this
    # hash on a config change replaces running instances, so it takes effect.
    ACCESS_CONFIG_SHA = nonsensitive(sha1(local.access_config))
  }
}

module "api_lambda" {
  source = "../api_lambda"

  namespace    = var.namespace
  env          = var.env
  is_prod      = var.is_prod
  project_name = "human-review-api"

  git_repo   = var.git_repo
  git_branch = var.git_branch

  parent_domain_name     = var.parent_domain_name
  domain_name            = var.domain_name
  create_acm_certificate = false
  acm_certificate_arn    = module.acm_certificate.certificate_arn

  # CodeBuild deploys real images; the module ignores image_uri changes.
  image_uri          = "${aws_ecr_repository.api.repository_url}:${var.bootstrap_image_tag}"
  lambda_description = "HumanReview API"
  lambda_timeout     = 30
  lambda_memory_size = 512

  environment_variables = local.lambda_env_vars

  tags = local.tags
}

resource "aws_cloudwatch_log_group" "api_lambda" {
  name              = "/aws/lambda/${module.api_lambda.lambda_function_name}"
  retention_in_days = var.log_retention_days

  tags = local.tags
}

resource "aws_iam_policy" "api_lambda" {
  name = "${local.id}-api-lambda"
  path = "/"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "GetAccessConfig"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter"]
        Resource = [aws_ssm_parameter.access_config.arn]
      },
      {
        Sid    = "ReviewTable"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
        ]
        Resource = [aws_dynamodb_table.review.arn]
      },
      {
        Sid      = "SesSend"
        Effect   = "Allow"
        Action   = ["ses:SendEmail"]
        Resource = ["arn:aws:ses:${local.region}:${local.account_id}:identity/${var.ses_identity}"]
      },
      {
        Sid      = "CreateExpirySchedules"
        Effect   = "Allow"
        Action   = ["scheduler:CreateSchedule"]
        Resource = ["arn:aws:scheduler:${local.region}:${local.account_id}:schedule/${aws_scheduler_schedule_group.expire.name}/*"]
      },
      {
        Sid      = "PassSchedulerRole"
        Effect   = "Allow"
        Action   = ["iam:PassRole"]
        Resource = [aws_iam_role.scheduler.arn]
        Condition = {
          StringEquals = { "iam:PassedToService" = "scheduler.amazonaws.com" }
        }
      },
      {
        # Task tokens aren't IAM resources; holding the token is the gate.
        Sid      = "StepFunctionsCallback"
        Effect   = "Allow"
        Action   = ["states:SendTaskSuccess", "states:SendTaskFailure"]
        Resource = "*"
      },
      {
        Sid      = "PublishEvents"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = [data.aws_ssm_parameter.event_bus_arn.value]
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "api_lambda" {
  role       = module.api_lambda.lambda_role_name
  policy_arn = aws_iam_policy.api_lambda.arn
}
