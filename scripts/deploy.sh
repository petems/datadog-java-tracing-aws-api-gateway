#!/usr/bin/env bash
# Build the app and deploy everything (AWS + Datadog) with Terraform.
# Usage: DD_API_KEY=... DD_APP_KEY=... [RUNTIME=tomcat-semeru] ./scripts/deploy.sh [-auto-approve]
#   RUNTIME unset: uses the Terraform `runtime` variable (terraform.tfvars, default springboot-corretto)
#   RUNTIME=springboot-corretto  Spring Boot jar on Corretto 21 (app/)
#   RUNTIME=tomcat-semeru        servlet WAR in standalone Tomcat 9 on IBM Semeru OpenJ9 17 (app-tomcat/)
source "$(dirname "$0")/_common.sh"

for t in aws terraform mvn jq curl; do need "$t"; done
need_env DD_API_KEY   # used by the Terraform Datadog provider (not by the Agent)
need_env DD_APP_KEY
check_aws

tf_args=()
if [[ -n "${RUNTIME:-}" ]]; then
  case "$RUNTIME" in springboot-corretto|tomcat-semeru) ;; *) echo "unknown RUNTIME '$RUNTIME'" >&2; exit 1 ;; esac
  tf_args+=(-var "runtime=$RUNTIME")
fi

# Build both apps: Terraform hashes the selected artifact, and the other one is a few seconds.
for dir in app app-tomcat; do
  echo "==> Building $dir"
  (cd "$ROOT/$dir" && OTEL_TRACES_EXPORTER='' mvn -q -B package -DskipTests)
done

echo "==> Terraform apply (runtime: ${RUNTIME:-from terraform vars})"
tf init -input=false -upgrade >/dev/null
tf apply -input=false ${tf_args[@]+"${tf_args[@]}"} "$@"

echo
echo "Deployed. The instance takes ~2-3 minutes to install the Agent and start the app."
echo "Next: ./scripts/test.sh, then ./scripts/verify.sh"
