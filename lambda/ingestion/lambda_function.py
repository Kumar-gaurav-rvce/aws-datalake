"""
Lambda ingestion function (simple): expects an event with 'body' as JSON (string or dict).
It writes each incoming event as a JSON object to s3://<bucket>/raw/year=YYYY/month=MM/day=DD/<uuid>.json
Environment variables:
 - DATA_LAKE_BUCKET  (required)
 - KMS_KEY_ARN       (optional)
"""

import json
import os
import uuid
from datetime import datetime
import boto3

s3 = boto3.client("s3")

BUCKET = os.environ.get("DATA_LAKE_BUCKET")
KMS_KEY_ARN = os.environ.get("KMS_KEY_ARN")

def _s3_key_for_now():
    now = datetime.utcnow()
    return now.strftime("raw/year=%Y/month=%m/day=%d/%H%M%S_") + str(uuid.uuid4()) + ".json"

def lambda_handler(event, context):
    # Accept either API Gateway-like event with body, or direct invocation with dict
    body = event.get("body") if isinstance(event, dict) and "body" in event else event
    if isinstance(body, str):
        try:
            payload = json.loads(body)
        except json.JSONDecodeError:
            payload = {"raw_string": body}
    else:
        payload = body

    key = _s3_key_for_now()
    payload_string = json.dumps(payload, default=str)

    put_args = {
        "Bucket": BUCKET,
        "Key": key,
        "Body": payload_string.encode("utf-8"),
    }

    if KMS_KEY_ARN:
        put_args["ServerSideEncryption"] = "aws:kms"
        put_args["SSEKMSKeyId"] = KMS_KEY_ARN

    s3.put_object(**put_args)

    return {
        "statusCode": 200,
        "body": json.dumps({"s3_key": key})
    }
