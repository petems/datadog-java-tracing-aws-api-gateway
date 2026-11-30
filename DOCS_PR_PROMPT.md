You're working in the `DataDog/documentation` repo. Update the Amazon API Gateway proxy tracing page so it
documents three things the tracers already support but the page doesn't mention. Open the result as a
**draft** PR; don't merge it.

## File

`hugo/content/en/tracing/trace_collection/proxy_setup/apigateway.md`

Edit the English page only. Don't touch the `ja`, `ko`, `fr` or `es` copies; the translation pipeline
handles those.

## Background: why this change

The page tells HTTP API (v2) users to send `x-dd-proxy: aws-apigateway`. That's correct and should
**stay the default**, because it's the only value every tracer accepts. Several tracers now also accept
`aws-httpapi` for v2 APIs. That value:

- names the inferred span `aws.httpapi` instead of `aws.apigateway`, so v1 and v2 APIs can be told apart
- sets `component:aws-httpapi`
- makes the tracer build the right resource ARN for `dd_resource_key`
  (`arn:aws:apigateway:<region>::/apis/<id>` instead of `.../restapis/<id>`), when the optional API ID and
  region headers are sent

A tracer that doesn't recognise `aws-httpapi` rejects the headers and creates **no** inferred span, so
the page has to present it as an opt-in that depends on the tracer version, never as a replacement.

Evidence (read these if you need to confirm anything):

| Tracer | `aws-httpapi` supported from | Source |
|---|---|---|
| Java | v1.61.0 | `DataDog/dd-trace-java`: `internal-api/src/main/java/datadog/trace/api/gateway/InferredProxySpan.java` (`SUPPORTED_PROXIES`, `computeArn`), added in PR #10561 |
| Node.js | v5.90.0 (v5 line) and v6.0.0 | `DataDog/dd-trace-js`: `packages/dd-trace/src/plugins/util/inferred_proxy.js`, PR #7171 |
| Python | v4.2.0 | `DataDog/dd-trace-py`: `ddtrace/_trace/_inferred_proxy.py`, release note `releasenotes/notes/feat-inferred-proxy-httpapi-headers-33a0d4d4c1d6c5a1.yaml`, PR #15564 |
| Go | not supported | `DataDog/dd-trace-go`: `instrumentation/httptrace/inferred_proxy.go` only knows `aws-apigateway` |
| .NET | not supported | `DataDog/dd-trace-dotnet`: `docs/development/InferredProxyServices.md` says so |
| PHP | not supported | `DataDog/dd-trace-php`: `tracer/inferred_proxy_headers.c` |

This was tested end to end with dd-trace-java 1.69.1 behind both a REST API and an HTTP API.
`aws-httpapi` produced an `aws.httpapi` root span with the Java service's `servlet.request` span as its
direct child.

## Changes to make

### 1. HTTP API (v2) tab: add an `aws-httpapi` opt-in

Leave the existing v2 header table as it is (`x-dd-proxy` = `aws-apigateway`). After the existing
`requestTimeEpoch` note and before the "Attach the parameter mapping" sentence, add a short paragraph
saying that with the tracer versions below you can set `x-dd-proxy` to `aws-httpapi`. Explain what it
changes: the span name `aws.httpapi`, `component:aws-httpapi`, and the ARN when the optional headers are
sent. Then add:

- a small table of minimum versions: Java v1.61.0, Node.js v5.90.0 or v6.0.0, Python v4.2.0. Link each
  version to its GitHub release tag using numbered reference links appended to the existing list at the
  bottom of the file. The list currently ends at `[9]`, so continue from `[10]`.
- a warning in the same format the page already uses:
  `<div class="alert alert-warning">...</div>`. It should say that Go, .NET, PHP, and older versions of
  the tracers above create no inferred span for `aws-httpapi`, so if any service behind the API uses one
  of them, keep `aws-apigateway`.

### 2. New section after the tabs: "Optional headers"

Add an `## Optional headers` section between `{{< /tabs >}}` and `## Update sampling rules`. Java, Node.js
and Python read these headers; the page doesn't list them today.

| Header | REST API (v1) value | HTTP API (v2) value | Effect |
|---|---|---|---|
| `x-dd-proxy-account-id` | `context.accountId` | `$context.accountId` | `account_id` tag |
| `x-dd-proxy-api-id` | `context.apiId` | `$context.apiId` | `apiid` tag |
| `x-dd-proxy-region` | `'<region>'` (static, with single quotes) | `<region>` (static) | `region` tag |
| `x-dd-proxy-resource-path` | `context.resourcePath` | none (see below) | templated `http.route` and resource name, for example `/users/{id}` instead of `/users/123` |

After the table, say that when both `x-dd-proxy-api-id` and `x-dd-proxy-region` are sent, the tracer
also sets `dd_resource_key` to the API's ARN.

Things to check while writing this section:
- **Resource path on v2:** HTTP APIs have no `$context.resourcePath` variable. `$context.routeKey`
  includes the HTTP method (`GET /items/{id}`) or is `$default`, so it isn't a valid value. Mark this
  header as REST API (v1) only, unless you find a documented v2 mapping in the tracer tests
  (`dd-trace-py` `tests/tracer/test_inferred_proxy.py`, or `DataDog/system-tests`
  `tests/integrations/test_inferred_proxy.py`).
- **Which tracers read which headers:** before claiming a header works "in all tracers", confirm it.
  .NET documents reading `x-dd-proxy-region` but not account-id, api-id or resource-path. If support
  differs, say which tracers honour each header, or limit the claim to Java, Node.js and Python.

The v1 values (`context.accountId`, `context.apiId`, static region) were tested against a real REST API
and produced the tags listed. The v2 values for account-id, api-id and region were tested against a real
HTTP API.

### 3. New subsection: how the inferred span's service is named

Put this right before or inside `## Update sampling rules`. That section already refers to "the API
Gateway service name shown in Datadog" without explaining where the name comes from. Cover:

- The inferred span's service is the value of `x-dd-proxy-domain-name`. For the default execute-api
  endpoint that's `<api-id>.execute-api.<region>.amazonaws.com`.
- Service names must start with a letter, so Datadog strips leading digits. An API ID such as
  `4abc12xyz9` shows up as service `abc12xyz9.execute-api.us-east-1.amazonaws.com`. Mention this,
  because users searching by service will otherwise miss the spans (searching by `@apiid` works).
- How to get a readable name: either serve the API from an API Gateway custom domain (the domain becomes
  the service name), or set `DD_SERVICE_MAPPING=<api-id>.execute-api.<region>.amazonaws.com:<name>` on the
  backend service. Tested: dd-trace-java applies service mapping to the inferred span
  (`DDSpanContext.internalSetServiceName` calls `mapServiceName`). Before saying it works for every
  tracer, check the others apply `DD_SERVICE_MAPPING` to the inferred span too; otherwise scope the
  statement to the tracers you've confirmed.
- Update the sampling rules example text so it's clear the `service` value is this name (raw domain,
  stripped domain, or mapped name).

## Constraints

- Follow Datadog docs style: second person, present tense, sentence-case headings, no marketing
  language. Use the shortcodes and formats already on the page (`{{< tabs >}}`, `{{% tab %}}`,
  `<div class="alert alert-...">`, numbered reference links at the bottom).
- Don't change the existing supported-versions table at the top. Its Java minimum (v1.56.0) is correct
  for the documented `aws-apigateway` setup.
- Don't change the CDK code samples. `datadog-cdk-constructs` hardcodes `aws-apigateway` for v2, which
  matches the default. A CDK opt-in for `aws-httpapi` is a separate change in that repo.
- Keep the diff focused on this page.

## Before opening the PR

1. Run the repo's local build or preview (see the repo README) and check the page renders: tabs work,
   the alert shows, the new reference links resolve.
2. Run any markdown or Vale linting the repo provides, and fix what it reports for your changes.
3. Open a **draft** PR. Title: `Document aws-httpapi, optional headers, and service naming for API Gateway tracing`.
   In the description:
   - summarise the three additions
   - include the version table and source links above as evidence
   - list what's verified (Java end to end, plus tracer source for JS and Python) and what isn't (any
     header or `DD_SERVICE_MAPPING` behaviour you couldn't confirm for a tracer)
   - ask a reviewer from the team that owns APM inferred proxy spans to confirm `aws.httpapi` spans
     are fully supported in the backend (service page, App and API Protection Endpoint Catalog,
     `dd_resource_key` linking to the AWS resource) before this merges
