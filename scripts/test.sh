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

for api in REST HTTP; do
  url_var="${api}_URL"; url="${!url_var}"
  echo
  echo "==> $api API: $url"
  echo "Headers the Java app received (these drive the inferred span):"
  curl -s "$url" | jq .receivedTracingHeaders
  for _ in $(seq 2 "$N"); do curl -s -o /dev/null "$url"; done
  echo "sent $N requests"
done

echo
echo "Give Datadog ~1 minute, then run ./scripts/verify.sh"
