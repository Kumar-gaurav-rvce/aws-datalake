#!/usr/bin/env bash
set -euo pipefail
if [ -z "${1:-}" ]; then
  echo "Usage: $0 <artifacts-bucket>"
  exit 1
fi
BUCKET=$1
aws s3 cp glue/scripts/glue_etl_nyc_taxi.py s3://$BUCKET/jobs/glue_etl_nyc_taxi.py
echo "Uploaded glue script to s3://$BUCKET/jobs/glue_etl_nyc_taxi.py"
