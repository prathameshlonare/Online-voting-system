variable "project_name" {
  description = "Project prefix for all resources"
  type        = string
  default     = "online-voting-system"
}

variable "environment" {
  description = "Deployment environment name"
  type        = string
  default     = "dev"
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "offline_plan" {
  description = "Skip AWS API credential checks for offline local and CI plans"
  type        = bool
  default     = false
}

variable "attendance_file_key" {
  description = "S3 object key for the attendance CSV"
  type        = string
  default     = "attendance.csv"
}