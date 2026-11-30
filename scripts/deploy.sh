#!/usr/bin/env bash
# Build the app and deploy everything (AWS + Datadog) with Terraform.
# Usage: DD_API_KEY=... DD_APP_KEY=... ./scripts/deploy.sh [-auto-approve]
source "$(dirname "$0")/_common.sh"

for t in aws terraform mvn jq curl; do need "$t"; done
need_env DD_API_KEY   # used by the Terraform Datadog provider (not by the Agent)
need_env DD_APP_KEY
check_aws

echo "==> Building app"
(cd "$ROOT/app" && OTEL_TRACES_EXPORTER='' mvn -q -B package -DskipTests)

echo "==> Terraform apply"
tf init -input=false -upgrade >/dev/null
tf apply -input=false "$@"

echo
echo "Deployed. The instance takes ~2-3 minutes to install the Agent and start the app."
echo "Next: ./scripts/test.sh, then ./scripts/verify.sh"
