"""
Helper script to start a Glue job (from a developer workstation).
Requires AWS credentials configured (boto3).
Set environment variables:
 - GLUE_JOB_NAME
 - SCRIPT_LOCATION (S3 path where glue_etl_nyc_taxi.py is uploaded)
 - READ_PATH and WRITE_PATH may be passed as Arguments
"""

import os
import boto3
import json
import time

glue = boto3.client("glue", region_name=os.environ.get("AWS_REGION", "us-east-1"))

def start_job(job_name, arguments=None):
    args = arguments or {}
    resp = glue.start_job_run(JobName=job_name, Arguments=args)
    return resp

if __name__ == "__main__":
    job_name = os.environ.get("GLUE_JOB_NAME")
    if not job_name:
        print("Please set GLUE_JOB_NAME environment variable.")
        exit(1)

    # Example extra args: --READ_PATH s3://.../raw/ --WRITE_PATH s3://.../processed/
    extra_args = {}
    if os.environ.get("READ_PATH"):
        extra_args["--READ_PATH"] = os.environ["READ_PATH"]
    if os.environ.get("WRITE_PATH"):
        extra_args["--WRITE_PATH"] = os.environ["WRITE_PATH"]

    resp = start_job(job_name, extra_args)
    print("Started job:", resp)
