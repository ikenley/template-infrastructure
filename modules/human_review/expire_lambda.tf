# ------------------------------------------------------------------------------
# Expire Lambda: invoked by a one-time EventBridge Scheduler schedule per
# review (created by the API). Marks a PENDING review EXPIRED and fails the
# Step Functions task. Not in the VPC: it only calls AWS APIs.
# ------------------------------------------------------------------------------

resource "aws_lambda_function" "expire" {
  function_name = local.expire_function_name
  description   = "HumanReview expire handler"
  role          = aws_iam_role.expire.arn

  image_uri    = "${aws_ecr_repository.api.repository_url}:${var.bootstrap_image_tag}"
  package_type = "Image"

  image_config {
    command = ["dist/index-expire-lambda.handler"]
  }

  timeout     = 30
  memory_size = 256

  environment {
    variables = local.lambda_env_vars
  }

  lifecycle {
    ignore_changes = [image_uri]
  }

  depends_on = [aws_cloudwatch_log_group.expire]

  tags = local.tags
}

resource "aws_cloudwatch_log_group" "expire" {
  name              = "/aws/lambda/${local.expire_function_name}"
  retention_in_days = var.log_retention_days

  tags = local.tags
}

resource "aws_iam_role" "expire" {
  name = local.expire_function_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "expire" {
  name = local.expire_function_name
  role = aws_iam_role.expire.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.expire.arn}:*"]
      },
      {
        Sid      = "ReviewTable"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
        Resource = [aws_dynamodb_table.review.arn]
      },
      {
        Sid      = "StepFunctionsCallback"
        Effect   = "Allow"
        Action   = ["states:SendTaskFailure"]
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

#------------------------------------------------------------------------------
# EventBridge Scheduler: the group the API creates schedules in, and the role
# schedules run as
#------------------------------------------------------------------------------

resource "aws_scheduler_schedule_group" "expire" {
  name = local.id

  tags = local.tags
}

resource "aws_iam_role" "scheduler" {
  name = "${local.id}-scheduler"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "scheduler.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = aws_scheduler_schedule_group.expire.arn }
      }
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "scheduler" {
  name = "${local.id}-scheduler"
  role = aws_iam_role.scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "InvokeExpire"
        Effect   = "Allow"
        Action   = ["lambda:InvokeFunction"]
        Resource = [aws_lambda_function.expire.arn]
      },
      {
        Sid      = "DeadLetter"
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = [aws_sqs_queue.expire_dlq.arn]
      },
    ]
  })
}

# Expiries that still fail after the scheduler's retries. A message here is a
# review stuck in PENDING; see alarms.tf.
resource "aws_sqs_queue" "expire_dlq" {
  name = "${local.id}-expire-dlq"

  sqs_managed_sse_enabled = true

  # 14 days, the SQS maximum
  message_retention_seconds = 1209600

  tags = local.tags
}
