"""
Lambda to start a Glue job when new S3 object is created.

Environment variables expected:
 - GLUE_JOB_NAME        (e.g. nyc-taxi-datalake-glue-job-rvce-ise)
 - DATA_LAKE_BUCKET     (s3 bucket name)
 - DEFAULT_READ_PREFIX  (optional, e.g. raw/)
 - DEFAULT_WRITE_PREFIX (optional, e.g. processed/)
 - AWS_REGION           (optional, default us-east-1)

Behavior:
 - For each S3 record in the event, it builds a read_path (prefix) and calls glue.start_job_run
   with arguments --READ_PATH and --WRITE_PATH.
 - To avoid starting a job per file for high-frequency uploads, you can modify this to batch.
"""
import os
import json
import boto3
from urllib.parse import unquote_plus

GLUE_JOB_NAME = os.environ.get("GLUE_JOB_NAME")
DATA_LAKE_BUCKET = os.environ.get("DATA_LAKE_BUCKET")
DEFAULT_READ_PREFIX = os.environ.get("DEFAULT_READ_PREFIX", "raw/")
DEFAULT_WRITE_PREFIX = os.environ.get("DEFAULT_WRITE_PREFIX", "processed/")
AWS_REGION = os.environ.get("REGION", "us-east-1")

glue = boto3.client("glue", region_name=AWS_REGION)

def make_s3_prefix(bucket, key):
    # If you want to run job for the full prefix containing this file, return prefix ending with /
    # Example: key = "raw/nyc_taxi_sample/yellow_trip.csv" -> return "s3://bucket/raw/nyc_taxi_sample/"
    if "/" in key:
        prefix = key.rsplit("/", 1)[0] + "/"
    else:
        prefix = ""
    return f"s3://{bucket}/{prefix}"

def start_glue_for_key(bucket, key):
    if not GLUE_JOB_NAME:
        raise RuntimeError("GLUE_JOB_NAME not set in environment")

    read_path = make_s3_prefix(bucket, key) or f"s3://{bucket}/{DEFAULT_READ_PREFIX}"
    write_path = f"s3://{bucket}/{DEFAULT_WRITE_PREFIX}"

    # Build arguments for Glue job - ensure leading --
    args = {
        "--READ_PATH": read_path,
        "--WRITE_PATH": write_path
    }

    resp = glue.start_job_run(JobName=GLUE_JOB_NAME, Arguments=args)
    return resp

def lambda_handler(event, context):
    # S3 PUT event format -> event['Records'] each has s3.bucket.name and s3.object.key
    responses = []
    for rec in event.get("Records", []):
        s3obj = rec.get("s3", {})
        bucket = s3obj.get("bucket", {}).get("name")
        key = s3obj.get("object", {}).get("key")
        if key and bucket:
            key = unquote_plus(key)
            try:
                resp = start_glue_for_key(bucket, key)
                responses.append({"key": key, "jobRunId": resp.get("JobRunId")})
            except Exception as e:
                responses.append({"key": key, "error": str(e)})
        else:
            responses.append({"error": "missing bucket/key in record", "record": rec})

    return {
        "statusCode": 200,
        "body": json.dumps(responses)
    }
