#!/usr/bin/env bash
# Download a real NYC yellow taxi month CSV and extract a small sample (requires internet)
# Usage: ./generate_sample_from_public.sh <output_csv>
set -euo pipefail

OUT=${1:-sample_data/yellow_tripdata_large_sample.csv}
URL="https://s3.amazonaws.com/nyc-tlc/trip+data/yellow_tripdata_2021-01.csv" # example; check latest URL if needed

echo "Downloading (this can be big). If you want small sample, cancel and use sample_data provided."
curl -L $URL -o /tmp/yellow_2021_01.csv
head -n 1000 /tmp/yellow_2021_01.csv > "$OUT"
echo "Saved sample to $OUT"
