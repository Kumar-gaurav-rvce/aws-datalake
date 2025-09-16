# remove bucket resource from the Terraform state (keeps the actual S3 bucket in AWS)
terraform state rm aws_s3_bucket.data_lake

# also remove the public access block state if present
terraform state rm aws_s3_bucket_public_access_block.block


# If you want Terraform to manage it again you can terraform import it.
terraform import aws_s3_bucket.data_lake my-bucket-name
