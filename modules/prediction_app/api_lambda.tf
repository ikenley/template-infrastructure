# ------------------------------------------------------------------------------
# Front-end: Static React application on S3 behind Cloudfront CDN
# ------------------------------------------------------------------------------

module "api_lambda" {
  source = "../api_lambda"

  namespace    = var.namespace
  env          = var.env
  is_prod      = var.is_prod
  project_name = var.name

  git_repo   = var.source_full_repository_id
  git_branch = var.source_branch_name

  parent_domain_name = var.domain_name
  domain_name        = "${var.dns_subdomain}.${var.domain_name}"

  create_acm_certificate = true

  image_uri            = "924586450630.dkr.ecr.us-east-1.amazonaws.com/ik-test-prediction-lambda:3"
  lambda_image_command = ["PredictionApi::PredictionApi.LambdaEntryPoint::FunctionHandlerAsync"]
  lambda_description   = "Predictions app API Lambda"
  lambda_timeout       = 60
  lambda_memory_size   = 2048

  environment_variables = {
    APP_ENV                          = var.env
    BASE_DOMAIN                      = var.domain_name
    CONNECTION_STRING_SSM_PARAM_NAME = aws_ssm_parameter.prediction_app_user__connection_string.name
    COGNITO_USER_POOL_ID             = var.auth_cognito_users_pool_id
    COGNITO_CLIENT_ID                = var.auth_client_id

    SCHEDULER_GROUP_NAME = aws_scheduler_schedule_group.revisit_prediction.name
    SCHEDULER_TARGET_ARN = module.revisit_prediction_lambda.lambda_function_arn
    SCHEDULER_ROLE_ARN   = aws_iam_role.revisit_prediction_scheduler.arn
    SCHEDULER_DLQ_ARN    = aws_sqs_queue.revisit_prediction_dlq.arn
  }

  tags = var.tags
}

resource "aws_iam_policy" "api_lambda" {
  name = "${local.id}-lambda"
  path = "/"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        "Sid" : "AllowSSMDescribeParameters",
        "Effect" : "Allow",
        "Action" : [
          "ssm:DescribeParameters"
        ],
        "Resource" : "*"
      },
      {
        "Sid" : "AllowSSMGetParameters",
        "Effect" : "Allow",
        "Action" : [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ],
        "Resource" : [
          aws_ssm_parameter.prediction_app_user__connection_string.arn,
          "arn:aws:ssm:*:${local.account_id}:parameter/prediction-app/app"
        ]
      },
      {
        "Sid" : "ManageReminderSchedules",
        "Effect" : "Allow",
        "Action" : [
          "scheduler:CreateSchedule",
          "scheduler:UpdateSchedule",
          "scheduler:DeleteSchedule"
        ],
        "Resource" : [
          "arn:aws:scheduler:${local.region}:${local.account_id}:schedule/${aws_scheduler_schedule_group.revisit_prediction.name}/*"
        ]
      },
      {
        "Sid" : "PassSchedulerRole",
        "Effect" : "Allow",
        "Action" : ["iam:PassRole"],
        "Resource" : [aws_iam_role.revisit_prediction_scheduler.arn],
        "Condition" : {
          "StringEquals" : { "iam:PassedToService" : "scheduler.amazonaws.com" }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "api_lambda" {
  role       = module.api_lambda.lambda_role_name
  policy_arn = aws_iam_policy.api_lambda.arn
}
