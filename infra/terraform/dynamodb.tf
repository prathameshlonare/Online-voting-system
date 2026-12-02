locals {
  prefix = "${var.project_name}-${var.environment}"
}

resource "aws_dynamodb_table" "config" {
  name         = "${local.prefix}-Config"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "config_key"

  attribute {
    name = "config_key"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_dynamodb_table" "candidates" {
  name         = "${local.prefix}-Candidates"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "candidate_id"

  attribute {
    name = "candidate_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_dynamodb_table" "votes" {
  name         = "${local.prefix}-Votes"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "student_id"
  range_key    = "role_voted_for"

  attribute {
    name = "student_id"
    type = "S"
  }

  attribute {
    name = "role_voted_for"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_dynamodb_table" "users" {
  name         = "${local.prefix}-Users"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "student_id"

  attribute {
    name = "student_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_dynamodb_table" "attendance" {
  name         = "${local.prefix}-Attendance"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "student_id"

  attribute {
    name = "student_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_s3_bucket" "attendance" {
  bucket = "${local.prefix}-attendance-data"
}

resource "aws_s3_bucket_public_access_block" "attendance" {
  bucket = aws_s3_bucket.attendance.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "attendance" {
  bucket = aws_s3_bucket.attendance.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}