variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "unique_suffix" {
  description = "Unique suffix for bucket names (e.g. your initials + random)"
  type        = string
  default     = "rvce-ise"
}

variable "project_name" {
  type    = string
  default = "nyc-taxi-datalake"
}

variable "owner_account_id" {
  description = "AWS Account ID owning the resources"
  type        = string
  default     = "161313707195"
}

variable "lambda_handler" {
  description = "Lambda handler (file.function or module.handler)"
  type        = string
  default     = "lambda_function.lambda_handler"
}

variable "lambda_runtime" {
  description = "Lambda runtime"
  type        = string
  default     = "python3.9"
}
