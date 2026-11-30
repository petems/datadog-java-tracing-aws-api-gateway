# shellcheck shell=bash
# Shared helpers, sourced by the other scripts.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$ROOT/terraform"

# Terraform/Maven clash with Claude Code's OTEL env vars; harmless elsewhere.
tf()  { OTEL_TRACES_EXPORTER='' terraform -chdir="$TF_DIR" "$@"; }
out() { tf output -raw "$1"; }

need() { command -v "$1" >/dev/null || { echo "missing required tool: $1" >&2; exit 1; }; }
need_env() { [[ -n "${!1:-}" ]] || { echo "set $1 first" >&2; exit 1; }; }

check_aws() {
  aws sts get-caller-identity >/dev/null 2>&1 || {
    echo "No valid AWS credentials (AWS_PROFILE='${AWS_PROFILE:-}'). Log in first, e.g. aws sso login" >&2
    exit 1
  }
}
