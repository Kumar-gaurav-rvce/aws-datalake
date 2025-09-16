#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
mkdir -p lambda/ingestion/build
zip -j lambda/ingestion/build/lambda_package.zip lambda/ingestion/lambda_function.py
echo "Packaged lambda at lambda/ingestion/build/lambda_package.zip"
