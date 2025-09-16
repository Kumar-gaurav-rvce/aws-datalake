#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR/infra/terraform"

echo "Packaging lambda locally (zip & upload via null_resource will also run in terraform)..."
bash "$ROOT_DIR/scripts/package_lambda.sh"

echo "Running terraform init..."
terraform init

echo "Running terraform apply..."
terraform apply -auto-approve
