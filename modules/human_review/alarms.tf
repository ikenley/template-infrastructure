#------------------------------------------------------------------------------
# Alarms -> SNS -> email
# - expire DLQ depth: a review whose expiry never ran (still PENDING)
# - reviews moved to ERROR (callback/event/side-effect failures)
# - Lambda errors on any of the three functions
#------------------------------------------------------------------------------

resource "aws_sns_topic" "alarms" {
  name = "${local.id}-alarms"

  tags = local.tags
}

data "aws_iam_policy_document" "alarms_sns" {
  statement {
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alarms.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alarms" {
  arn    = aws_sns_topic.alarms.arn
  policy = data.aws_iam_policy_document.alarms_sns.json
}

resource "aws_sns_topic_subscription" "alarms" {
  for_each = toset(var.alarm_emails)

  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_cloudwatch_metric_alarm" "expire_dlq" {
  alarm_name        = "${local.id}-expire-dlq"
  alarm_description = "A review expiry failed after all retries; the review is still PENDING"

  namespace   = "AWS/SQS"
  metric_name = "ApproximateNumberOfMessagesVisible"
  dimensions  = { QueueName = aws_sqs_queue.expire_dlq.name }

  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1

  # SQS emits no datapoints for an empty queue, so missing data is the healthy case
  treat_missing_data = "notBreaching"

  alarm_actions = [aws_sns_topic.alarms.arn]
  ok_actions    = [aws_sns_topic.alarms.arn]

  tags = local.tags
}

# The API and expire handler log "Review moved to ERROR" at error level.
# A plain-text term match works whatever the Lambda log format.
locals {
  review_error_log_groups = {
    api    = aws_cloudwatch_log_group.api_lambda.name
    expire = aws_cloudwatch_log_group.expire.name
  }
  metric_namespace = "HumanReview/${var.env}"
}

resource "aws_cloudwatch_log_metric_filter" "review_error" {
  for_each = local.review_error_log_groups

  name           = "${local.id}-${each.key}-review-error"
  log_group_name = each.value
  pattern        = "\"Review moved to ERROR\""

  metric_transformation {
    name          = "ReviewErrors"
    namespace     = local.metric_namespace
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "review_error" {
  alarm_name        = "${local.id}-review-error"
  alarm_description = "One or more reviews moved to ERROR; search the API/expire logs for \"Review moved to ERROR\""

  namespace   = local.metric_namespace
  metric_name = "ReviewErrors"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alarms.arn]
  ok_actions    = [aws_sns_topic.alarms.arn]

  depends_on = [aws_cloudwatch_log_metric_filter.review_error]

  tags = local.tags
}

locals {
  lambda_functions = {
    api      = module.api_lambda.lambda_function_name
    expire   = aws_lambda_function.expire.function_name
    sfn-shim = aws_lambda_function.sfn_shim.function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  for_each = local.lambda_functions

  alarm_name        = "${local.id}-${each.key}-lambda-errors"
  alarm_description = "${each.value} invocations failed"

  namespace   = "AWS/Lambda"
  metric_name = "Errors"
  dimensions  = { FunctionName = each.value }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alarms.arn]
  ok_actions    = [aws_sns_topic.alarms.arn]

  tags = local.tags
}
