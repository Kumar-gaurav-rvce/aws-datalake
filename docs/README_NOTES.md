Notes:
- Upload `glue/scripts/glue_etl_nyc_taxi.py` to S3 and create a Glue Job using the Glue console or Terraform.
- Create a Glue database `data_lake_db`.
- Use Athena DDL (see README.md) to create EXTERNAL TABLE pointing to processed/ path and run `MSCK REPAIR TABLE`.
