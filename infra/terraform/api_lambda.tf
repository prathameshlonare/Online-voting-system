locals {
  lambda_src_dir = "${path.module}/../../backend/lambda"

  common_cognito_env = {
    COGNITO_USER_POOL_ID  = aws_cognito_user_pool.main.id
    COGNITO_APP_CLIENT_ID = aws_cognito_user_pool_client.web.id
    COGNITO_REGION        = var.aws_region
  }

  api_lambdas = {
    addCandidate = {
      source_file = "addCandidate.py"
      env         = merge(local.common_cognito_env, { CANDIDATES_TABLE_NAME = aws_dynamodb_table.candidates.name })
    }
    checkEligibility = {
      source_file = "checkEligibility.py"
      env = merge(local.common_cognito_env, {
        CONFIG_TABLE_NAME      = aws_dynamodb_table.config.name
        S3_BUCKET_NAME         = aws_s3_bucket.attendance.id
        S3_ATTENDANCE_FILE_KEY = var.attendance_file_key
      })
    }
    declearResult = {
      source_file = "declearResult.py"
      env         = merge(local.common_cognito_env, { CONFIG_TABLE_NAME = aws_dynamodb_table.config.name })
    }
    getCandidate = {
      source_file = "getCandidate.py"
      env         = { CANDIDATES_TABLE_NAME = aws_dynamodb_table.candidates.name }
    }
    getElectionStatus = {
      source_file = "getElectionStatus.py"
      env         = merge(local.common_cognito_env, { CONFIG_TABLE_NAME = aws_dynamodb_table.config.name })
    }
    getVotingResults = {
      source_file = "getVotingResults.py"
      env = merge(local.common_cognito_env, {
        VOTES_TABLE_NAME      = aws_dynamodb_table.votes.name
        CANDIDATES_TABLE_NAME = aws_dynamodb_table.candidates.name
      })
    }
    resetElectionCycle = {
      source_file = "resetElectionCycle.py"
      env = merge(local.common_cognito_env, {
        CONFIG_TABLE_NAME = aws_dynamodb_table.config.name
        VOTES_TABLE_NAME  = aws_dynamodb_table.votes.name
      })
    }
    startElection = {
      source_file = "startElection.py"
      env         = merge(local.common_cognito_env, { CONFIG_TABLE_NAME = aws_dynamodb_table.config.name })
    }
    stopElection = {
      source_file = "stopElection.py"
      env         = merge(local.common_cognito_env, { CONFIG_TABLE_NAME = aws_dynamodb_table.config.name })
    }
    submitVote = {
      source_file = "submitVote.py"
      env = merge(local.common_cognito_env, {
        VOTES_TABLE_NAME  = aws_dynamodb_table.votes.name
        CONFIG_TABLE_NAME = aws_dynamodb_table.config.name
      })
    }
    uploadStudentMaster = {
      source_file = "uploadStudentMaster.py"
      env = {
        USERS_TABLE_NAME      = aws_dynamodb_table.users.name
        ATTENDANCE_TABLE_NAME = aws_dynamodb_table.attendance.name
      }
    }
  }

  api_routes = {
    get_candidates      = { resource = "candidates", method = "GET", lambda = "getCandidate", auth = false }
    post_candidates     = { resource = "candidates", method = "POST", lambda = "addCandidate", auth = true }
    get_eligibility     = { resource = "eligibility", method = "GET", lambda = "checkEligibility", auth = true }
    get_election_status = { resource = "election_status", method = "GET", lambda = "getElectionStatus", auth = false }
    start_election      = { resource = "election_start", method = "POST", lambda = "startElection", auth = true }
    stop_election       = { resource = "election_stop", method = "POST", lambda = "stopElection", auth = true }
    declare_election    = { resource = "election_declare", method = "POST", lambda = "declearResult", auth = true }
    reset_election      = { resource = "election_reset", method = "POST", lambda = "resetElectionCycle", auth = true }
    submit_vote         = { resource = "vote", method = "POST", lambda = "submitVote", auth = true }
    get_results         = { resource = "results", method = "GET", lambda = "getVotingResults", auth = true }
    upload_master       = { resource = "upload", method = "POST", lambda = "uploadStudentMaster", auth = true }
  }
}

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_exec" {
  name               = "${local.prefix}-lambda-exec"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "lambda_permissions" {
  statement {
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:DeleteItem",
      "dynamodb:Scan",
      "dynamodb:Query",
      "dynamodb:BatchWriteItem"
    ]
    resources = [
      aws_dynamodb_table.config.arn,
      aws_dynamodb_table.candidates.arn,
      aws_dynamodb_table.votes.arn,
      aws_dynamodb_table.users.arn,
      aws_dynamodb_table.attendance.arn
    ]
  }

  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.attendance.arn}/*"]
  }

  statement {
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]
    resources = ["arn:aws:logs:${var.aws_region}:*:log-group:/aws/lambda/${local.prefix}-*"]
  }
}

resource "aws_iam_role_policy" "lambda_least_privilege" {
  name   = "${local.prefix}-lambda-policy"
  role   = aws_iam_role.lambda_exec.id
  policy = data.aws_iam_policy_document.lambda_permissions.json
}

data "archive_file" "pre_signup" {
  type        = "zip"
  source_file = "${local.lambda_src_dir}/validateStudentRegistration.py"
  output_path = "${path.module}/.build/validateStudentRegistration.zip"
}

resource "aws_lambda_function" "pre_signup" {
  function_name    = "${local.prefix}-validateStudentRegistration"
  role             = aws_iam_role.lambda_exec.arn
  runtime          = "python3.12"
  handler          = "validateStudentRegistration.lambda_handler"
  filename         = data.archive_file.pre_signup.output_path
  source_code_hash = data.archive_file.pre_signup.output_base64sha256
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      ELIGIBILITY_TABLE_NAME = aws_dynamodb_table.attendance.name
    }
  }
}

data "archive_file" "api_handlers" {
  for_each    = local.api_lambdas
  type        = "zip"
  source_file = "${local.lambda_src_dir}/${each.value.source_file}"
  output_path = "${path.module}/.build/${each.key}.zip"
}

resource "aws_lambda_function" "api_handlers" {
  for_each         = local.api_lambdas
  function_name    = "${local.prefix}-${each.key}"
  role             = aws_iam_role.lambda_exec.arn
  runtime          = "python3.12"
  handler          = "${each.key}.lambda_handler"
  filename         = data.archive_file.api_handlers[each.key].output_path
  source_code_hash = data.archive_file.api_handlers[each.key].output_base64sha256
  timeout          = 15
  memory_size      = 256

  environment {
    variables = each.value.env
  }
}

resource "aws_api_gateway_rest_api" "voting" {
  name        = "${local.prefix}-api"
  description = "Serverless Voting System REST API"
}

resource "aws_api_gateway_authorizer" "cognito" {
  name          = "${local.prefix}-cognito-auth"
  rest_api_id   = aws_api_gateway_rest_api.voting.id
  type          = "COGNITO_USER_POOLS"
  provider_arns = [aws_cognito_user_pool.main.arn]
}

resource "aws_api_gateway_resource" "top_level" {
  for_each    = toset(["candidates", "eligibility", "vote", "results", "upload", "election"])
  rest_api_id = aws_api_gateway_rest_api.voting.id
  parent_id   = aws_api_gateway_rest_api.voting.root_resource_id
  path_part   = each.key
}

resource "aws_api_gateway_resource" "election_actions" {
  for_each    = toset(["status", "start", "stop", "declare", "reset"])
  rest_api_id = aws_api_gateway_rest_api.voting.id
  parent_id   = aws_api_gateway_resource.top_level["election"].id
  path_part   = each.key
}

locals {
  resource_ids = {
    candidates       = aws_api_gateway_resource.top_level["candidates"].id
    eligibility      = aws_api_gateway_resource.top_level["eligibility"].id
    vote             = aws_api_gateway_resource.top_level["vote"].id
    results          = aws_api_gateway_resource.top_level["results"].id
    upload           = aws_api_gateway_resource.top_level["upload"].id
    election_status  = aws_api_gateway_resource.election_actions["status"].id
    election_start   = aws_api_gateway_resource.election_actions["start"].id
    election_stop    = aws_api_gateway_resource.election_actions["stop"].id
    election_declare = aws_api_gateway_resource.election_actions["declare"].id
    election_reset   = aws_api_gateway_resource.election_actions["reset"].id
  }
}

resource "aws_api_gateway_method" "endpoints" {
  for_each      = local.api_routes
  rest_api_id   = aws_api_gateway_rest_api.voting.id
  resource_id   = local.resource_ids[each.value.resource]
  http_method   = each.value.method
  authorization = each.value.auth ? "COGNITO_USER_POOLS" : "NONE"
  authorizer_id = each.value.auth ? aws_api_gateway_authorizer.cognito.id : null
}

resource "aws_api_gateway_integration" "endpoints" {
  for_each                = local.api_routes
  rest_api_id             = aws_api_gateway_rest_api.voting.id
  resource_id             = local.resource_ids[each.value.resource]
  http_method             = aws_api_gateway_method.endpoints[each.key].http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.api_handlers[each.value.lambda].invoke_arn
}

resource "aws_lambda_permission" "apigw" {
  for_each      = local.api_routes
  statement_id  = "AllowAPIGW-${each.key}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api_handlers[each.value.lambda].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.voting.execution_arn}/*/*"
}

resource "aws_api_gateway_deployment" "prod" {
  rest_api_id = aws_api_gateway_rest_api.voting.id

  triggers = {
    redeployment = sha1(jsonencode([
      for k, v in aws_api_gateway_integration.endpoints : "${k}:${v.uri}"
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [aws_api_gateway_integration.endpoints]
}

resource "aws_api_gateway_stage" "prod" {
  deployment_id = aws_api_gateway_deployment.prod.id
  rest_api_id   = aws_api_gateway_rest_api.voting.id
  stage_name    = var.environment
}