terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  required_version = ">= 1.2.0"
}

provider "aws" {
  region = var.aws_region
}

# -------------------------
# KMS Key
# -------------------------
resource "aws_kms_key" "datalake" {
  description             = "KMS key for the data lake S3 buckets"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  tags = {
    Project = var.project_name
  }
}

resource "aws_kms_alias" "datalake_alias" {
  name          = "alias/${var.project_name}-${var.unique_suffix}"
  target_key_id = aws_kms_key.datalake.id
}

# -------------------------
# Data Lake S3 Bucket
# -------------------------
resource "aws_s3_bucket" "data_lake" {
  bucket = "${var.project_name}-${var.unique_suffix}"
  acl    = "private"

  versioning {
    enabled = true
  }

  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        kms_master_key_id = aws_kms_key.datalake.arn
        sse_algorithm     = "aws:kms"
      }
    }
  }

  tags = {
    Name    = "${var.project_name}"
    Project = var.project_name
  }

    lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "block" {
  bucket = aws_s3_bucket.data_lake.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -------------------------
# Artifact Bucket (for lambda & glue scripts)
# -------------------------
resource "aws_s3_bucket" "artifacts" {
  bucket = "${var.project_name}-artifacts-${var.unique_suffix}"
  acl    = "private"

  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        kms_master_key_id = aws_kms_key.datalake.arn
        sse_algorithm     = "aws:kms"
      }
    }
  }

  tags = {
    Project = var.project_name
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts_block" {
  bucket = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -------------------------
# IAM: Lambda Role (for ingestion and small tasks)
# -------------------------
data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_exec" {
  name               = "${var.project_name}-lambda-${var.unique_suffix}"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  tags = {
    Project = var.project_name
  }
}

resource "aws_iam_role_policy" "lambda_policy" {
  name = "lambda-s3-kms-policy-${var.unique_suffix}"
  role = aws_iam_role.lambda_exec.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket"
        ],
        Resource = [
          aws_s3_bucket.data_lake.arn,
          "${aws_s3_bucket.data_lake.arn}/*"
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "s3:PutObject",
          "s3:GetObject"
        ],
        Resource = [
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "kms:GenerateDataKey",
          "kms:Encrypt",
          "kms:Decrypt"
        ],
        Resource = [
          aws_kms_key.datalake.arn
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

# -------------------------
# IAM: Glue Role
# -------------------------
data "aws_iam_policy_document" "glue_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "glue_service_role" {
  name = "${var.project_name}-glue-${var.unique_suffix}"
  assume_role_policy = data.aws_iam_policy_document.glue_assume_role.json
  tags = {
    Project = var.project_name
  }
}

resource "aws_iam_role_policy" "glue_policy" {
  name = "glue-s3-kms-policy-${var.unique_suffix}"
  role = aws_iam_role.glue_service_role.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket",
          "s3:DeleteObject"
        ],
        Resource = [
          aws_s3_bucket.data_lake.arn,
          "${aws_s3_bucket.data_lake.arn}/*",
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "kms:GenerateDataKey",
          "kms:Encrypt",
          "kms:Decrypt"
        ],
        Resource = [
          aws_kms_key.datalake.arn
        ]
      },
      {
        Effect = "Allow",
        Action = [
          "glue:*",
          "logs:*",
          "cloudwatch:*",
          "iam:PassRole"
        ],
        Resource = "*"
      }
    ]
  })
}

# -------------------------
# Package Ingest Lambda (local) and upload to artifacts bucket
# This null_resource zips lambda/ingestion and uploads it (requires aws cli & zip)
# -------------------------
data "local_file" "lambda_ingest_main" {
  filename = "${path.module}/../../lambda/ingestion/lambda_function.py"
}

resource "null_resource" "package_lambda_ingest" {
  triggers = {
    source_md5 = md5(data.local_file.lambda_ingest_main.content)
  }

  provisioner "local-exec" {
    command = <<EOT
set -e
ROOT="${path.module}/../.."
cd "${path.module}/../.."
mkdir -p lambda/ingestion/build
zip -j lambda/ingestion/build/lambda_package.zip lambda/ingestion/lambda_function.py
aws s3 cp lambda/ingestion/build/lambda_package.zip s3://${aws_s3_bucket.artifacts.bucket}/lambda_package_${var.unique_suffix}.zip
EOT
    interpreter = ["/bin/bash", "-c"]
  }
}

resource "aws_s3_object" "lambda_ingest_zip" {
  bucket = aws_s3_bucket.artifacts.id
  key    = "lambda_package_${var.unique_suffix}.zip"
  source = "${path.module}/../../lambda/ingestion/build/lambda_package.zip"
  depends_on = [null_resource.package_lambda_ingest]
}

# -------------------------
# Ensure Glue script is uploaded (using Terraform S3 object)
# -------------------------
resource "aws_s3_object" "glue_script" {
  bucket = aws_s3_bucket.artifacts.id
  key    = "jobs/glue_etl_nyc_taxi.py"
  source = "${path.module}/../../glue/scripts/glue_etl_nyc_taxi.py"
  etag   = filemd5("${path.module}/../../glue/scripts/glue_etl_nyc_taxi.py")
}

# -------------------------
# Lambda function (ingest)
# -------------------------
resource "aws_lambda_function" "ingest" {
  function_name = "${var.project_name}-ingest-${var.unique_suffix}"
  s3_bucket     = aws_s3_bucket.artifacts.id
  s3_key        = aws_s3_object.lambda_ingest_zip.key
  handler       = var.lambda_handler
  runtime       = var.lambda_runtime
  role          = aws_iam_role.lambda_exec.arn
  timeout       = 30
  environment {
    variables = {
      DATA_LAKE_BUCKET = aws_s3_bucket.data_lake.id
      KMS_KEY_ARN      = aws_kms_key.datalake.arn
    }
  }
  depends_on = [aws_s3_object.lambda_ingest_zip]
}

resource "aws_lambda_permission" "allow_s3" {
  statement_id  = "AllowExecutionFromS3"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ingest.function_name
  principal     = "s3.amazonaws.com"
}

# -------------------------
# Glue Catalog DB
# -------------------------
resource "aws_glue_catalog_database" "datalake_db" {
  name = "data_lake_db"
}

# -------------------------
# Glue Crawler (crawl raw)
# -------------------------
resource "aws_glue_crawler" "raw_crawler" {
  name = "${var.project_name}-crawler-${var.unique_suffix}"
  database_name = aws_glue_catalog_database.datalake_db.name
  role = aws_iam_role.glue_service_role.arn

  s3_target {
    path = "s3://${aws_s3_bucket.data_lake.bucket}/raw/"
  }

  configuration = jsonencode({
    Version = 1.0
  })

  schema_change_policy {
    delete_behavior = "LOG"
    update_behavior = "UPDATE_IN_DATABASE"
  }

  depends_on = [aws_iam_role.glue_service_role]
}

# -------------------------
# Glue Job (serverless Spark via glueetl)
# -------------------------
resource "aws_glue_job" "nyc_taxi_etl" {
  name     = "${var.project_name}-glue-job-${var.unique_suffix}"
  role_arn = aws_iam_role.glue_service_role.arn
  glue_version = "3.0"
  number_of_workers = 5
  worker_type = "G.1X"

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.artifacts.bucket}/${aws_s3_object.glue_script.key}"
  }

  default_arguments = {
    "--TempDir"   = "s3://${aws_s3_bucket.artifacts.bucket}/tmp/"
    "--JOB_NAME"  = "${var.project_name}-glue-job-${var.unique_suffix}"
    "--READ_PATH" = "s3://${aws_s3_bucket.data_lake.bucket}/raw/"
    "--WRITE_PATH"= "s3://${aws_s3_bucket.data_lake.bucket}/processed/"
  }

  max_retries = 0
  timeout     = 2880
  depends_on  = [aws_s3_object.glue_script]
}

# -------------------------
# Glue Trigger: scheduled run every hour (cron expression)
# -------------------------
resource "aws_glue_trigger" "hourly_trigger" {
  name = "${var.project_name}-hourly-trigger-${var.unique_suffix}"
  type = "SCHEDULED"
  description = "Hourly trigger to run the NYC taxi ETL"
  schedule = "cron(0 * * * ? *)" # every hour at 0 minutes

  actions {
    job_name = aws_glue_job.nyc_taxi_etl.name
  }

  depends_on = [aws_glue_job.nyc_taxi_etl]
}

# -------------------------
# ========== NEW: Glue-trigger Lambda (S3 -> Lambda -> start Glue job)
# -------------------------

# Package trigger lambda (local zip + upload). Expects file at lambda/trigger_glue/lambda_function.py
data "local_file" "lambda_trigger_main" {
  filename = "${path.module}/../../lambda/trigger_glue/lambda_function.py"
  # if file absent, terraform plan will show an error — ensure file exists
}

resource "null_resource" "package_lambda_trigger" {
  triggers = {
    source_md5 = md5(data.local_file.lambda_trigger_main.content)
  }

  provisioner "local-exec" {
    command = <<EOT
set -e
ROOT="${path.module}/../.."
cd "${path.module}/../.."
mkdir -p lambda/trigger_glue/build
zip -j lambda/trigger_glue/build/lambda_trigger_package.zip lambda/trigger_glue/lambda_function.py
aws s3 cp lambda/trigger_glue/build/lambda_trigger_package.zip s3://${aws_s3_bucket.artifacts.bucket}/lambda_trigger_${var.unique_suffix}.zip
EOT
    interpreter = ["/bin/bash", "-c"]
  }
}

resource "aws_s3_object" "lambda_trigger_zip" {
  bucket = aws_s3_bucket.artifacts.id
  key    = "lambda_trigger_${var.unique_suffix}.zip"
  source = "${path.module}/../../lambda/trigger_glue/build/lambda_trigger_package.zip"
  depends_on = [null_resource.package_lambda_trigger]
}

# IAM role for trigger lambda (separate role for least-privilege)
data "aws_iam_policy_document" "lambda_trigger_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_trigger_role" {
  name               = "${var.project_name}-glue-trigger-lambda-${var.unique_suffix}"
  assume_role_policy = data.aws_iam_policy_document.lambda_trigger_assume.json
  tags = {
    Project = var.project_name
  }
}

# Inline policy for trigger lambda: start glue job, read S3 object metadata, CloudWatch logs
resource "aws_iam_role_policy" "lambda_trigger_policy" {
  name = "lambda-trigger-policy-${var.unique_suffix}"
  role = aws_iam_role.lambda_trigger_role.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Sid = "GlueStart",
        Effect = "Allow",
        Action = [
          "glue:StartJobRun",
          "glue:GetJob",
          "glue:GetJobRun"
        ],
        Resource = [
          aws_glue_job.nyc_taxi_etl.arn
        ]
      },
      {
        Sid = "S3Read",
        Effect = "Allow",
        Action = [
          "s3:GetObject",
          "s3:ListBucket"
        ],
        Resource = [
          aws_s3_bucket.data_lake.arn,
          "${aws_s3_bucket.data_lake.arn}/*"
        ]
      },
      {
        Sid = "Logs",
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

# Lambda function that triggers Glue
resource "aws_lambda_function" "glue_trigger" {
  function_name = "${var.project_name}-glue-trigger-${var.unique_suffix}"
  s3_bucket     = aws_s3_bucket.artifacts.id
  s3_key        = aws_s3_object.lambda_trigger_zip.key
  handler       = "lambda_function.lambda_handler"
  runtime       = "python3.9"
  role          = aws_iam_role.lambda_trigger_role.arn
  timeout       = 60

  environment {
    variables = {
      GLUE_JOB_NAME       = aws_glue_job.nyc_taxi_etl.name
      DATA_LAKE_BUCKET    = aws_s3_bucket.data_lake.id
      DEFAULT_READ_PREFIX = "raw/"
      DEFAULT_WRITE_PREFIX= "processed/"
      REGION          = var.aws_region
    }
  }

  depends_on = [aws_s3_object.lambda_trigger_zip, aws_iam_role.lambda_trigger_role]
}

# Permission so S3 can invoke the Lambda
resource "aws_lambda_permission" "allow_s3_invoke_trigger" {
  statement_id  = "AllowS3InvokeTrigger"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.glue_trigger.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.data_lake.arn
}

# S3 bucket notification linking raw/ prefix to the glue_trigger lambda
# Note: aws_s3_bucket_notification replaces existing notification for the bucket. If you have other notifications, merge here.
resource "aws_s3_bucket_notification" "data_lake_notification" {
  bucket = aws_s3_bucket.data_lake.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.glue_trigger.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "raw/"
    # filter_suffix = ".csv"  # optional: only trigger on .csv files
  }

  depends_on = [aws_lambda_permission.allow_s3_invoke_trigger]
}

# -------------------------
# Outputs
# -------------------------
output "data_lake_bucket" {
  value = aws_s3_bucket.data_lake.id
}

output "artifacts_bucket" {
  value = aws_s3_bucket.artifacts.id
}

output "lambda_function_name" {
  value = aws_lambda_function.ingest.function_name
}

output "glue_job_name" {
  value = aws_glue_job.nyc_taxi_etl.name
}

output "glue_crawler_name" {
  value = aws_glue_crawler.raw_crawler.name
}

output "glue_trigger_name" {
  value = aws_glue_trigger.hourly_trigger.name
}

output "glue_s3_event_lambda" {
  value = aws_lambda_function.glue_trigger.function_name
}
