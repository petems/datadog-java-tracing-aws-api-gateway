# dd-trace-java + AWS API Gateway inferred spans: minimal test

Checks the triage claim that dd-trace-java (1.56.0+) creates **inferred proxy spans**
for AWS API Gateway REST (v1, `aws-apigateway`) and HTTP (v2, `aws-httpapi`) APIs
when `DD_TRACE_INFERRED_PROXY_SERVICES_ENABLED=true`.

## What gets built

```
curl ──► API Gateway REST API (v1)  ─┐  each injects x-dd-proxy-* headers
curl ──► API Gateway HTTP API (v2)  ─┤
                                     ▼
                    VPC Link ─► internal NLB :80 ─► EC2 :8080
                                                    ├─ Spring Boot app (no tracing code)
                                                    │   java -javaagent:dd-java-agent.jar
                                                    │   DD_TRACE_INFERRED_PROXY_SERVICES_ENABLED=true
                                                    └─ Datadog Agent ─► Datadog
```

Datadog side (also in Terraform, `terraform/datadog.tf`):
* a dedicated **API key** for the Agent, stored in SSM and revoked on destroy
* an **APM retention filter** keeping 100% of spans for `env:apigw-test`, so the
  verify script can always find them through the Spans API

No Datadog AWS integration is needed. The Java tracer builds the inferred span
entirely from the headers API Gateway injects.

## Expected result

For each API, one trace that looks like this:

| span | service | notes |
|---|---|---|
| `aws.apigateway` (REST) / `aws.httpapi` (HTTP) | `<api-id>.execute-api.<region>.amazonaws.com` | **trace root**, `component`, `stage`, `apiid`, `account_id`, `region` tags |
| └ `servlet.request` | `java-apigw-demo` | the Java service, **child of the inferred span** |
|   └ `spring.handler` | `java-apigw-demo` | `springboot-corretto` runtime only |

With `RUNTIME=tomcat-semeru` there is no Spring, so the trace is just the gateway span and one
`servlet.request` child with `component=tomcat-server` (and the tag `apigw_runtime:tomcat-semeru`).

If the feature doesn't work, `servlet.request` is the root and there is no gateway span.

What it looks like in Datadog (REST API trace, with the service renamed through `DD_SERVICE_MAPPING`):
the purple `aws.apigateway` span from `java-apigw-rest-gateway` is the root, and the Java service's
`GET /hello` and `DemoApplication.hello` spans sit under it.

![Flame graph: aws.apigateway inferred span as root, Java servlet and handler spans as children](docs/trace-flame-graph.png)

Traces for `GET /health` have no gateway span. Those are the load balancer's health checks, which go
straight to the instance without passing through API Gateway. Filter on `resource_name:"GET /hello"` to
see only API Gateway traffic.

## Prerequisites

* `aws` CLI with working credentials (e.g. `export AWS_PROFILE=my-profile && aws sso login`)
* `terraform` >= 1.5, `mvn` + JDK 21+, `jq`, `curl`
* Datadog **API key** and **application key** for the target org (the app key
  needs permission to create API keys and retention filters, and to read spans)

## Run it

```bash
export DD_API_KEY=...        # used by Terraform's Datadog provider and verify.sh
export DD_APP_KEY=...
export AWS_PROFILE=my-profile
# optional: terraform/terraform.tfvars, e.g.
#   extra_tags   = { owner = "you@example.com" }   # tags your AWS account policy requires
#   datadog_site = "datadoghq.eu"

./scripts/deploy.sh          # mvn package + terraform apply (~5 min, VPC Links are slow)
./scripts/test.sh            # waits for backend, sends 10 requests to each API, prints headers received
./scripts/verify.sh          # queries the Datadog Spans API and checks root/child relationship
./scripts/destroy.sh         # tear down
```

`verify.sh` prints a PASS/FAIL per API plus a link to the trace in Datadog.
Manual check: **APM → Traces**, query `env:apigw-test`, open a trace.

## Runtimes

`deploy.sh` can deploy one of two backends to the same stack. Both run the same `/hello` + `/health` endpoints.

| `RUNTIME` | Backend | Java | Tracer integration |
|---|---|---|---|
| `springboot-corretto` (default) | Spring Boot 3 fat jar, embedded Tomcat (`app/`) | Amazon Corretto 21 | `-javaagent` on `java -jar` |
| `tomcat-semeru` | plain servlet WAR as ROOT in standalone Apache Tomcat 9 (`app-tomcat/`) | IBM Semeru 17.0.8.1, OpenJ9 0.40.0 (`java.vendor=IBM Corporation`) | `-javaagent` in `CATALINA_OPTS`, `component=tomcat-server` |

```bash
RUNTIME=tomcat-semeru ./scripts/deploy.sh   # swaps the EC2 instance; API Gateways/NLB stay
./scripts/test.sh                           # also prints the JVM vendor/version for tomcat-semeru
./scripts/verify.sh                         # also prints the child span's component
```

`RUNTIME` is passed as `-var` for that one apply only. A later plain `./scripts/deploy.sh` goes back to the
default. To make the choice stick, set `runtime = "tomcat-semeru"` in `terraform/terraform.tfvars`.
Change the versions with `semeru_url` + `semeru_sha256` and `tomcat_version` + `tomcat_sha512`: the bootstrap
refuses archives that don't match the pinned checksum.

## Knobs

| Variable | Default | Why you'd change it |
|---|---|---|
| `dd_java_agent_version` | `1.69.1` | `1.55.0` shows the "before" behaviour (no inferred span); `aws-httpapi` needs 1.61.0+ |
| `http_api_proxy_value` | `aws-httpapi` | The public docs currently tell v2 users to send `aws-apigateway`; set it to that to test the documented path (span becomes `aws.apigateway`) |
| `datadog_site` | `datadoghq.com` | Other DD sites |
| `aws_region` | `us-east-1` | |

## Debugging

* `test.sh` prints the `x-dd-proxy-*` headers the app actually received. If
  they're missing, the problem is in API Gateway, not the tracer.
* Shell onto the box: `aws ssm start-session --target $(terraform -chdir=terraform output -raw instance_id)`
  * bootstrap log: `sudo tail -f /var/log/cloud-init-output.log`
  * app + tracer startup log (look for `inferred` in the config dump): `sudo journalctl -u apigw-demo`
  * agent: `sudo datadog-agent status` (APM section)
* **Gateway service names:** by default the tracer names the inferred span's service after the
  API domain (`<api-id>.execute-api.<region>.amazonaws.com`), and Datadog strips leading digits
  (`4abc12xyz9...` becomes `abc12xyz9...`). This stack sets `DD_SERVICE_MAPPING` on the app so the
  spans show as `java-apigw-rest-gateway` / `java-apigw-http-gateway` (variables
  `rest_api_service_name` / `http_api_service_name`). `verify.sh` matches on the `@apiid` tag, so it
  works either way.
* HTTP API (v2) only gives second precision for `requestTimeEpoch`, so the
  inferred span's start time is approximate (documented limitation).

## Files

```
app/                     Spring Boot app (echoes the proxy headers it receives)
app-tomcat/              same endpoints as a plain servlet WAR, for runtime = tomcat-semeru
terraform/backend.tf     VPC, EC2, NLB, IAM, S3 artifact
terraform/apigateway.tf  REST + HTTP APIs with the x-dd-proxy-* header mappings  <- the bit that matters
terraform/datadog.tf     Datadog API key, retention filter, SSM parameter
terraform/user_data.sh.tftpl  installs Agent + Corretto + dd-java-agent, runs app via systemd
terraform/user_data_tomcat_semeru.sh.tftpl  installs Agent + Semeru + Tomcat 9 + dd-java-agent, deploys WAR as ROOT
scripts/                 deploy / test / verify / destroy
```

See [FINDINGS.md](FINDINGS.md) for the v2 `aws-httpapi` vs docs research.

Reference: https://docs.datadoghq.com/tracing/trace_collection/proxy_setup/apigateway/
