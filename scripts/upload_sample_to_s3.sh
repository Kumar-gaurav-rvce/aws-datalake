#!/usr/bin/env bash
# Upload local sample CSV to the data lake raw prefix
# Usage: ./upload_sample_to_s3.sh <bucket-name>
set -euo pipefail

BUCKET=${1:-""}
if [ -z "$BUCKET" ]; then
  echo "Usage: $0 <bucket-name>"
  exit 1
fi

RAW_PREFIX="raw/nyc_taxi_sample/"

aws s3 cp sample_data/yellow_tripdata_sample.csv s3://$BUCKET/${RAW_PREFIX}yellow_tripdata_sample.csv

echo "Uploaded sample to s3://$BUCKET/${RAW_PREFIX}yellow_tripdata_sample.csv"
