#!/usr/bin/env bash
# Send traffic through both API Gateway flavours.
# Usage: ./scripts/test.sh [requests-per-api]
source "$(dirname "$0")/_common.sh"
N="${1:-10}"

REST_URL="$(out rest_api_url)"
HTTP_URL="$(out http_api_url)"; export REST_URL HTTP_URL

echo "==> Waiting for backend to be healthy behind the REST API (up to ~5 min)"
for _ in $(seq 1 60); do
  code="$(curl -s -o /dev/null -w '%{http_code}' "$REST_URL" || true)"
  [[ "$code" == "200" ]] && break
  printf '.'; sleep 5
done
echo
[[ "$code" == "200" ]] || { echo "backend never returned 200 (last: $code). Check: aws ssm start-session --target $(out instance_id), then journalctl -u apigw-demo / cloud-init-output.log" >&2; exit 1; }

# verify.sh only accepts spans from after this point, so traces from an earlier
# deployment (e.g. before a runtime switch) can't satisfy it.
date -u +%Y-%m-%dT%H:%M:%SZ >"$ROOT/.last-test-run"

for api in REST HTTP; do
  url_var="${api}_URL"; url="${!url_var}"
  echo
  echo "==> $api API: $url"
  body="$(curl -s "$url")"
  if jq -e .jvm >/dev/null <<<"$body"; then   # only the tomcat-semeru app reports this
    echo "Runtime that served it:"
    jq .jvm <<<"$body"
  fi
  echo "Headers the Java app received (these drive the inferred span):"
  jq .receivedTracingHeaders <<<"$body"
  for _ in $(seq 2 "$N"); do curl -s -o /dev/null "$url"; done
  echo "sent $N requests"
done

echo
echo "Give Datadog ~1 minute, then run ./scripts/verify.sh"
