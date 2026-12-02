locals {
  all_lambda_names = merge(
    { validateStudentRegistration = aws_lambda_function.pre_signup.function_name },
    { for k, fn in aws_lambda_function.api_handlers : k => fn.function_name }
  )
}

resource "aws_cloudwatch_log_group" "lambdas" {
  for_each          = local.all_lambda_names
  name              = "/aws/lambda/${each.value}"
  retention_in_days = 14
}

resource "aws_cloudwatch_metric_alarm" "submit_vote_errors" {
  alarm_name          = "${local.prefix}-submitVote-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "Alert when submitVote Lambda throws errors"

  dimensions = {
    FunctionName = aws_lambda_function.api_handlers["submitVote"].function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "api_5xx" {
  alarm_name          = "${local.prefix}-api-5xx"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "5XXError"
  namespace           = "AWS/ApiGateway"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "Alert on API Gateway 5XX responses"

  dimensions = {
    ApiName = aws_api_gateway_rest_api.voting.name
    Stage   = aws_api_gateway_stage.prod.stage_name
  }
}