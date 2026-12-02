output "api_invoke_url" {
  description = "API Gateway stage invoke URL"
  value       = aws_api_gateway_stage.prod.invoke_url
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID"
  value       = aws_cognito_user_pool.main.id
}

output "cognito_app_client_id" {
  description = "Cognito User Pool web client ID"
  value       = aws_cognito_user_pool_client.web.id
}

output "attendance_bucket_name" {
  description = "S3 bucket storing student attendance CSV"
  value       = aws_s3_bucket.attendance.id
}

output "dynamodb_table_names" {
  description = "Managed DynamoDB tables"
  value = [
    aws_dynamodb_table.config.name,
    aws_dynamodb_table.candidates.name,
    aws_dynamodb_table.votes.name,
    aws_dynamodb_table.users.name,
    aws_dynamodb_table.attendance.name
  ]
}

output "lambda_function_names" {
  description = "Managed Lambda handler names"
  value       = values(local.all_lambda_names)
}