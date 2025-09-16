# NYC Taxi S3 Data Lake (Portfolio Project)

This repository implements a portfolio-ready serverless S3 Data Lake using the NYC Yellow Taxi sample dataset.

## What it contains
- Terraform infra to create an encrypted, versioned S3 bucket, KMS key, and IAM roles.
- A Lambda ingestion function to write events into `raw/`.
- A Glue PySpark ETL script that converts CSV -> partitioned Parquet and writes to `processed/`.
- Sample NYC taxi CSV and helper scripts to upload sample data to S3.
- GitHub Actions workflow for Terraform checks.

## Quickstart (developer)
1. Edit `infra/terraform/variables.tf` with your `unique_suffix` and `owner_account_id`.
2. `cd infra/terraform && terraform init && terraform apply`
3. Note the bucket name output (e.g., `nyc-taxi-datalake-<suffix>`).
4. Upload sample CSV:

5. Create a Glue Job:
- Upload `glue/scripts/glue_etl_nyc_taxi.py` to S3 (e.g., `s3://<bucket>/jobs/glue_etl_nyc_taxi.py`)
- Create a Glue job using the IAM role output by Terraform; set script location to the uploaded script.
- Provide job arguments `--READ_PATH s3://<bucket>/raw/ --WRITE_PATH s3://<bucket>/processed/`
6. Run the Glue job and wait for completion.
7. In Athena, create a database `data_lake_db` and create an external table (see Athena DDL below).

## Athena DDL (example)
```sql
CREATE DATABASE IF NOT EXISTS data_lake_db;

CREATE EXTERNAL TABLE IF NOT EXISTS data_lake_db.yellow_taxi (
vendorid string,
tpep_pickup_datetime timestamp,
tpep_dropoff_datetime timestamp,
passenger_count double,
trip_distance double,
ratecodeid string,
store_and_fwd_flag string,
pulocationid string,
dolocationid string,
payment_type string,
fare_amount double,
extra double,
mta_tax double,
tip_amount double,
tolls_amount double,
improvement_surcharge double,
total_amount double
)
PARTITIONED BY (year int, month int, day int)
STORED AS PARQUET
LOCATION 's3://<bucket>/processed/';
