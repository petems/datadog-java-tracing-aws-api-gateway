# Findings: HTTP API (v2) `x-dd-proxy` value, docs vs tracers

Researched 2026-11-30 against tracer `master` branches and the docs source
(`DataDog/documentation`, `hugo/content/en/tracing/trace_collection/proxy_setup/apigateway.md`).

## TL;DR

The docs aren't wrong, but they're incomplete. For v2 they tell everyone to send `x-dd-proxy: aws-apigateway`,
which is the only value every tracer accepts. Some tracers now also accept `aws-httpapi`, which:

* names the span `aws.httpapi` instead of `aws.apigateway`, so v1 and v2 can be told apart
* sets `component:aws-httpapi`
* builds the correct `dd_resource_key` ARN (`arn:aws:apigateway:<region>::/apis/<id>`). With
  `aws-apigateway` on a v2 API the tracer builds `.../restapis/<id>`, which points at the wrong
  resource type (Java: `InferredProxySpan.computeArn`; JS has the same logic).

Sending `aws-httpapi` to a tracer that doesn't know it is **worse than nothing**: the header fails
`isValid()` and no inferred span is created. That's why the docs can't just switch the value.

## Which tracers accept `aws-httpapi` (v2)

| Tracer | `aws-apigateway` (v1, and v2 per docs) | `aws-httpapi` |
|---|---|---|
| Java | 1.56.0+ | **1.61.0+** (added in #10561, 2026-03-05) |
| Node.js | 4.50.0+ / 5.26.0+ | **5.90.0+ / 6.0.0+** (#7171) |
| Python | 3.1.0+ | **4.2.0+** (#15564) |
| Go | 1.72.1+ | not supported |
| .NET | 3.15.0+ | not supported (its dev docs say so) |
| PHP | 1.8.0+ | not supported |

So the triage note's "1.56.0 supports both aws-apigateway and aws-httpapi" isn't accurate. 1.56.0
supports v2 APIs through the documented `aws-apigateway` value; the dedicated `aws-httpapi` value
needs 1.61.0.

Tested in this repo with dd-trace-java 1.69.1: `aws-httpapi` gives an `aws.httpapi` root span with
the Java servlet span as its child (see `scripts/verify.sh`).

## Other doc gaps found while testing

1. **Optional headers aren't documented.** `x-dd-proxy-account-id` (`context.accountId`),
   `x-dd-proxy-api-id` (`context.apiId`), `x-dd-proxy-region` (static) and
   `x-dd-proxy-resource-path` (`context.resourcePath`) are read by Java/JS/Python. They add the
   `account_id`, `apiid` and `region` tags, plus `dd_resource_key` (needs region + api-id), and give
   a templated `http.route` and resource name.
2. **Service naming isn't explained.** The inferred span's service is the `x-dd-proxy-domain-name`
   value, so by default it's `<random-id>.execute-api.<region>.amazonaws.com`. If the API ID starts
   with digits, Datadog strips them (`4abc12xyz9...` becomes service `abc12xyz9...`). Fixes: use an API
   Gateway custom domain, or set `DD_SERVICE_MAPPING=<domain>:<friendly-name>` on the backend app
   (Java applies it to the inferred span through `DDSpanContext.internalSetServiceName` →
   `mapServiceName`; this repo does that).
3. **CDK constructs** (`DataDog/datadog-cdk-constructs`, `src/apigateway/parameters.ts`) hardcode
   `aws-apigateway` for v2 and send none of the optional headers. That's consistent with the docs,
   but could offer an opt-in `aws-httpapi` variant. It's a separate repo and a separate change.

## Recommendation

* **Docs PR: yes, worth opening**, as an addition rather than a correction. Keep `aws-apigateway` as
  the default v2 value and add a note with the version table above. Optionally document the extra
  headers and the service-naming tip. Draft below.
* **Before opening it**, check with the team that owns inferred proxy spans that `aws.httpapi` spans are
  fully supported downstream (service page, Endpoint Catalog, dd_resource_key linking to AWS resources).
  The Python release note ties the change to App and API Protection's Endpoint Catalog, so that team
  is a good place to ask.
* Nothing needs fixing in dd-trace-java. Go, .NET and PHP lack `aws-httpapi`; that's a parity gap to
  report to those teams, not a bug.

---

## Draft docs change (HTTP API (v2) tab)

After the existing v2 header table and the `requestTimeEpoch` note, add:

```markdown
**Distinguishing HTTP APIs from REST APIs**: With the following tracer versions, you can set
`x-dd-proxy` to `aws-httpapi` instead of `aws-apigateway`. The inferred span is then named
`aws.httpapi` (instead of `aws.apigateway`), and the AWS resource it links to is the HTTP API.

| Runtime | Minimum version for `aws-httpapi` |
| ------- | --------------------------------- |
| Java    | v1.61.0                           |
| Node.js | v5.90.0 or v6.0.0                 |
| Python  | v4.2.0                            |

<div class="alert alert-warning">Tracers that don't support <code>aws-httpapi</code> (Go, .NET, PHP,
and older versions of the tracers above) create no inferred span for that value. If any service behind
the API uses one of these tracers, keep <code>aws-apigateway</code>.</div>
```

Optional section after the tabs:

```markdown
## Optional headers

| Header                       | REST API (v1)        | HTTP API (v2)      | Adds                          |
| ---------------------------- | -------------------- | ------------------ | ----------------------------- |
| `x-dd-proxy-account-id`      | `context.accountId`  | `$context.accountId` | `account_id` tag            |
| `x-dd-proxy-api-id`          | `context.apiId`      | `$context.apiId`     | `apiid` tag                 |
| `x-dd-proxy-region`          | `'us-east-1'`        | `us-east-1`          | `region` tag                |
| `x-dd-proxy-resource-path`   | `context.resourcePath` | none (v1 only)*    | templated `http.route` / resource |

When both `x-dd-proxy-api-id` and `x-dd-proxy-region` are sent, the tracer also sets
`dd_resource_key` to the API's ARN.

## Service name

The inferred span's service is the value of `x-dd-proxy-domain-name`, by default
`<api-id>.execute-api.<region>.amazonaws.com`. To use a readable name, either put the API behind a
custom domain, or set `DD_SERVICE_MAPPING=<api-id>.execute-api.<region>.amazonaws.com:<name>` on the
backend service.
```

\* HTTP APIs have no `$context.resourcePath`, and `$context.routeKey` includes the method, so there's no clean v2 value.

For the full instructions to hand to an agent in the docs repo, see [DOCS_PR_PROMPT.md](DOCS_PR_PROMPT.md).
