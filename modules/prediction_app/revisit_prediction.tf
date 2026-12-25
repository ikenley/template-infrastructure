# ------------------------------------------------------------------------------
# revisit_prediction Lambda function
# ------------------------------------------------------------------------------

locals {
  revisit_prediction_id = "${local.id}-revisit-prediction"
}

# ------------------------------------------------------------------------------
# Revisit Prediction Lambda Function: emails the reminder for one prediction.
# Invoked by a one-time EventBridge Scheduler schedule. It never queries Aurora,
# so that the cluster can stay paused, and doesn't need to be in the VPC.
# ------------------------------------------------------------------------------

module "revisit_prediction_lambda" {
  source = "terraform-aws-modules/lambda/aws"

  function_name = local.revisit_prediction_id
  description   = "Sends the reminder email for a Prediction on its revisit_on date"
  handler       = "index.handler"
  runtime       = "nodejs22.x"
  publish       = true
  timeout       = 60 # 60 seconds

  source_path = "${path.module}/revisit_prediction/src"

  # The function used to be in the VPC. Lambda needs these permissions to delete
  # its old network interfaces, so only remove this once they are gone.
  attach_network_policy = true

  create_async_event_config = true
  attach_async_event_policy = true
  maximum_retry_attempts    = 2
  destination_on_failure    = aws_sqs_queue.revisit_prediction_dlq.arn

  environment_variables = {
    Serverless        = "Terraform"
    SES_EMAIL_ADDRESS = var.ses_email_address
    USER_TABLE_NAME   = data.aws_ssm_parameter.user_table_name.value
  }

  tags = local.tags
}

resource "aws_iam_policy" "revisit_prediction" {
  name = local.revisit_prediction_id

  policy = jsonencode({
    "Version" : "2012-10-17",
    "Statement" : [
      {
        "Sid" : "Ses",
        "Effect" : "Allow",
        "Action" : ["ses:SendEmail", "ses:SendRawEmail"],
        "Resource" : var.ses_email_arn
      },
      {
        "Sid" : "DynamoDB",
        "Effect" : "Allow",
        "Action" : ["dynamodb:GetItem"],
        "Resource" : "arn:aws:dynamodb:*:*:table/${data.aws_ssm_parameter.user_table_name.value}"
      }
    ]
  })

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "revisit_prediction" {
  role       = module.revisit_prediction_lambda.lambda_role_name
  policy_arn = aws_iam_policy.revisit_prediction.arn
}

#------------------------------------------------------------------------------
# EventBridge Scheduler: the group the API creates schedules in, and the role
# schedules run as. The API creates one self-deleting schedule per prediction.
#------------------------------------------------------------------------------

resource "aws_scheduler_schedule_group" "revisit_prediction" {
  name = local.revisit_prediction_id

  tags = local.tags
}

resource "aws_iam_role" "revisit_prediction_scheduler" {
  name = "${local.revisit_prediction_id}-scheduler"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "scheduler.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = aws_scheduler_schedule_group.revisit_prediction.arn }
      }
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "revisit_prediction_scheduler" {
  name = "${local.revisit_prediction_id}-scheduler"
  role = aws_iam_role.revisit_prediction_scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "InvokeRevisitPrediction"
        Effect   = "Allow"
        Action   = ["lambda:InvokeFunction"]
        Resource = [module.revisit_prediction_lambda.lambda_function_arn]
      },
      {
        Sid      = "DeadLetter"
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = [aws_sqs_queue.revisit_prediction_dlq.arn]
      },
    ]
  })
}

# Reminders that were never sent. Scheduler writes here if it can't invoke the
# Lambda, and the Lambda's failure destination does if every attempt throws.
resource "aws_sqs_queue" "revisit_prediction_dlq" {
  name = "${local.revisit_prediction_id}-dlq"

  sqs_managed_sse_enabled = true

  # 14 days, the SQS maximum
  message_retention_seconds = 1209600

  tags = local.tags
}
