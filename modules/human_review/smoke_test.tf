# ------------------------------------------------------------------------------
# Optional smoke-test state machine (create_smoke_test = true). Requests a
# review through the sfn-shim and branches on the outcome, exercising the
# deployed path end to end: STS token -> allowlist -> DynamoDB -> SES email ->
# expiry schedule -> Step Functions callback.
#
# Start an execution with {} (expires in 5 minutes), or e.g.
#   {"expires_in_minutes": 30, "title": "Approve me"}
# Left alone, it should end in "Expired". Approving or denying needs the UI.
# ------------------------------------------------------------------------------

locals {
  smoke_test_id     = "${local.id}-smoke-test"
  smoke_test_notify = length(var.smoke_test_notify) > 0 ? var.smoke_test_notify : var.allowed_human_emails
}

resource "aws_sfn_state_machine" "smoke_test" {
  count = var.create_smoke_test ? 1 : 0

  name     = local.smoke_test_id
  role_arn = aws_iam_role.smoke_test[0].arn
  type     = "STANDARD"

  definition = jsonencode({
    Comment       = "HumanReview smoke test: request a review via the sfn-shim and branch on the outcome"
    QueryLanguage = "JSONata"
    StartAt       = "RequestReview"
    States = {
      RequestReview = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke.waitForTaskToken"
        Arguments = {
          FunctionName = aws_lambda_function.sfn_shim.arn
          Payload = {
            task_token = "{% $states.context.Task.Token %}"
            review = {
              api_version    = "1"
              task_type      = "HUMAN_REVIEW_SMOKE_TEST"
              schema_version = "1"
              title          = "{% $exists($states.input.title) ? $states.input.title : 'HumanReview smoke test' %}"
              description    = "{% 'Started by Step Functions execution ' & $states.context.Execution.Name & '. Approve, deny, or let it expire.' %}"
              notify         = local.smoke_test_notify
              expires_at     = "{% $fromMillis($millis() + ($exists($states.input.expires_in_minutes) ? $states.input.expires_in_minutes : 5) * 60000) %}"
              payload = {
                content_type = "text/markdown"
                content      = "{% '# Smoke test\n\nExecution `' & $states.context.Execution.Name & '`, started ' & $states.context.Execution.StartTime & '.' %}"
              }
              response_schema = {
                type = "object"
                properties = {
                  note = { type = "string", title = "Note", default = "Looks good" }
                }
              }
            }
          }
        }
        # Must outlast the longest expiry you test with; expiry should end it first.
        TimeoutSeconds = 7200
        Retry = [{
          ErrorEquals     = ["HumanReview.CreateFailed"]
          IntervalSeconds = 5
          MaxAttempts     = 2
          BackoffRate     = 2
        }]
        Catch = [
          { ErrorEquals = ["HumanReview.Expired"], Next = "Expired", Output = "{% $states.errorOutput %}" },
          { ErrorEquals = ["States.ALL"], Next = "Failed", Output = "{% $states.errorOutput %}" },
        ]
        Next = "Decision"
      }
      Decision = {
        Type    = "Choice"
        Choices = [{ Condition = "{% $states.input.decision = 'APPROVE' %}", Next = "Approved" }]
        Default = "Denied"
      }
      Approved = { Type = "Succeed" }
      Denied   = { Type = "Succeed" }
      Expired = {
        Type    = "Succeed"
        Comment = "The expected outcome when nobody decides before expires_at"
      }
      Failed = {
        Type  = "Fail"
        Error = "{% $states.input.Error %}"
        Cause = "{% $states.input.Cause %}"
      }
    }
  })

  tags = local.tags
}

resource "aws_iam_role" "smoke_test" {
  count = var.create_smoke_test ? 1 : 0

  name = local.smoke_test_id

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "states.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
      }
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "smoke_test" {
  count = var.create_smoke_test ? 1 : 0

  name = local.smoke_test_id
  role = aws_iam_role.smoke_test[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "InvokeShim"
      Effect   = "Allow"
      Action   = ["lambda:InvokeFunction"]
      Resource = [aws_lambda_function.sfn_shim.arn, "${aws_lambda_function.sfn_shim.arn}:*"]
    }]
  })
}

output "smoke_test_state_machine_arn" {
  value = var.create_smoke_test ? aws_sfn_state_machine.smoke_test[0].arn : null
}
