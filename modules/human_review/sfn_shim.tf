# ------------------------------------------------------------------------------
# sfn-shim: the Lambda a Step Functions .waitForTaskToken task invokes. It
# creates the review with an STS web identity token and fails the task itself
# if it can't. Its role is allowlisted in the access config (config.tf).
# State machines need lambda:InvokeFunction on it (ARN in SSM, see outputs.tf).
# ------------------------------------------------------------------------------

locals {
  sfn_shim_id = "${local.id}-sfn-shim"
}

resource "aws_lambda_function" "sfn_shim" {
  function_name = local.sfn_shim_id
  description   = "Creates HumanReview reviews for Step Functions"
  role          = aws_iam_role.sfn_shim.arn

  image_uri    = "${aws_ecr_repository.sfn_shim.repository_url}:${var.bootstrap_image_tag}"
  package_type = "Image"

  timeout     = 60
  memory_size = 256

  environment {
    variables = {
      HUMAN_REVIEW_API_URL  = local.api_url
      HUMAN_REVIEW_AUDIENCE = "human-review"
      NODE_OPTIONS          = "--enable-source-maps"
    }
  }

  lifecycle {
    ignore_changes = [image_uri]
  }

  depends_on = [aws_cloudwatch_log_group.sfn_shim]

  tags = local.tags
}

resource "aws_cloudwatch_log_group" "sfn_shim" {
  name              = "/aws/lambda/${local.sfn_shim_id}"
  retention_in_days = var.log_retention_days

  tags = local.tags
}

resource "aws_iam_role" "sfn_shim" {
  name = local.sfn_shim_id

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

resource "aws_iam_role_policy" "sfn_shim" {
  name = local.sfn_shim_id
  role = aws_iam_role.sfn_shim.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.sfn_shim.arn}:*"]
      },
      {
        Sid      = "WebIdentityToken"
        Effect   = "Allow"
        Action   = ["sts:GetWebIdentityToken"]
        Resource = "*"
      },
      {
        Sid      = "FailTask"
        Effect   = "Allow"
        Action   = ["states:SendTaskFailure"]
        Resource = "*"
      },
    ]
  })
}
