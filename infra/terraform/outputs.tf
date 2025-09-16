output "bucket_name" {
  description = "S3 bucket name for the data lake"
  value       = aws_s3_bucket.data_lake.id
}

output "lambda_role" {
  value = aws_iam_role.lambda_exec.name
}

output "glue_role" {
  value = aws_iam_role.glue_service_role.name
}
