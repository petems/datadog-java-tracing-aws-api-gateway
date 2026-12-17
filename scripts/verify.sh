#!/usr/bin/env bash
# Check in Datadog that each API produced an inferred proxy span as the trace
# root, with the Java service's servlet span as its direct child.
# Usage: DD_API_KEY=... DD_APP_KEY=... ./scripts/verify.sh
source "$(dirname "$0")/_common.sh"
need_env DD_API_KEY; need_env DD_APP_KEY; need jq

SITE="$(out datadog_site)"
ENV="$(out dd_env)"
SERVICE="$(out dd_service)"
REST_DOMAIN="$(out rest_api_domain)"
HTTP_DOMAIN="$(out http_api_domain)"
HTTP_OP="$(out http_api_span_name)"
RUNTIME="$(out runtime)"

# Only look at spans from the latest test.sh run (it writes this file before sending traffic).
STAMP="$ROOT/.last-test-run"
[[ -f "$STAMP" ]] || { echo "no $STAMP: run ./scripts/test.sh first" >&2; exit 1; }
FROM="$(cat "$STAMP")"
echo "Runtime: $RUNTIME. Considering spans since $FROM (last test.sh run)."

case "$SITE" in datadoghq.com|datadoghq.eu) APP="https://app.$SITE" ;; *) APP="https://$SITE" ;; esac

spans() { # $1 = query; prints the JSON response
  curl -sS -X POST "https://api.$SITE/api/v2/spans/events/search" \
    -H "DD-API-KEY: $DD_API_KEY" -H "DD-APPLICATION-KEY: $DD_APP_KEY" \
    -H 'Content-Type: application/json' \
    -d "$(jq -n --arg q "$1" --arg from "$FROM" '{data:{type:"search_request",attributes:{
          filter:{query:$q,from:$from,to:"now"},sort:"-timestamp",page:{limit:50}}}}')"
}

check() { # $1 = label, $2 = operation name, $3 = API domain, $4 = expected service name
  local label="$1" op="$2" want_svc="$4" api_id="${3%%.*}" resp root trace_id root_id
  echo
  # Match on the apiid tag, not service: Datadog strips leading digits from
  # service names, so an API id like "46abc..." shows up as service "abc...".
  echo "==> $label: looking for operation_name:$op @apiid:$api_id env:$ENV"
  for _ in $(seq 1 18); do   # spans can take a minute or two to be searchable
    resp="$(spans "operation_name:$op @apiid:$api_id env:$ENV")"
    root="$(jq -c '.data[0].attributes // empty' <<<"$resp")"
    [[ -n "$root" ]] && break
    printf '.'; sleep 10
  done
  echo
  if [[ -z "$root" ]]; then
    echo "FAIL: no $op span found. API response:" >&2
    jq -c '.errors // .meta // .' <<<"$resp" >&2
    return 1
  fi

  trace_id="$(jq -r .trace_id <<<"$root")"
  root_id="$(jq -r .span_id <<<"$root")"
  local svc; svc="$(jq -r .service <<<"$root")"
  if [[ "$svc" == "$want_svc" ]]; then
    echo "OK: inferred span service is '$svc' (renamed via DD_SERVICE_MAPPING)"
  else
    echo "NOTE: inferred span service is '$svc', expected '$want_svc' (older span, or DD_SERVICE_MAPPING not applied)"
  fi
  echo "Inferred span tags:"
  jq '{service, resource_name, span_id, parent_id,
       component: (.custom.component // .tags),
       stage: .custom.stage, url: .custom.http.url, status: .custom.http.status_code,
       account_id: .custom.account_id, apiid: .custom.apiid, region: .custom.region}' <<<"$root"

  echo "All spans in trace $trace_id:"
  local trace
  trace="$(spans "trace_id:$trace_id")"
  jq -r '.data[].attributes
         | [.service, (.custom.operation_name // .operation_name // "-"), (.custom.component // "-"), .resource_name, .span_id, .parent_id]
         | @tsv' <<<"$trace" | column -t -s $'\t' | sed 's/^/  /'

  # Pass condition: a direct child of the inferred span, from the Java service, made by
  # Tomcat's server integration, and tagged by the runtime Terraform says is deployed.
  # Only the tomcat-semeru bootstrap sets DD_TAGS=apigw_runtime:..., so no tag means springboot-corretto.
  local child_filter='select(.service==$s and (.parent_id|tostring)==$p)'
  if jq -e --arg s "$SERVICE" --arg p "$root_id" --arg rt "$RUNTIME" \
       "[.data[].attributes | $child_filter
         | select(.custom.component==\"tomcat-server\")
         | select((.custom.apigw_runtime // \"springboot-corretto\")==\$rt)] | length > 0" \
       <<<"$trace" >/dev/null; then
    echo "PASS: $SERVICE span (component=tomcat-server, runtime=$RUNTIME) is a child of the $op inferred span"
  else
    echo "FAIL: no $SERVICE child of $root_id with component=tomcat-server and runtime=$RUNTIME. Children found:" >&2
    jq -c --arg s "$SERVICE" --arg p "$root_id" \
      "[.data[].attributes | $child_filter | {component: .custom.component, apigw_runtime: .custom.apigw_runtime}]" \
      <<<"$trace" >&2
    return 1
  fi
  echo "View: $APP/apm/trace/$trace_id"
}

rc=0
check "REST API (v1)" aws.apigateway "$REST_DOMAIN" "$(out rest_api_service)" || rc=1
check "HTTP API (v2)" "$HTTP_OP"     "$HTTP_DOMAIN" "$(out http_api_service)" || rc=1
echo
[[ $rc -eq 0 ]] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"
exit $rc
