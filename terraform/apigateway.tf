# --- API Gateway ------------------------------------------------------------
#
# Both API flavours front the same backend so one deploy tests both code paths
# in dd-trace-java's InferredProxySpan:
#   * REST API (v1) -> x-dd-proxy: aws-apigateway -> span "aws.apigateway"
#   * HTTP API (v2) -> x-dd-proxy: aws-httpapi    -> span "aws.httpapi"
#
# The only Datadog-specific part is the set of x-dd-proxy-* headers each
# integration injects. Header list from:
# https://docs.datadoghq.com/tracing/trace_collection/proxy_setup/apigateway/

data "aws_caller_identity" "current" {}

# The tracer names the inferred span's service after x-dd-proxy-domain-name,
# i.e. "<random-api-id>.execute-api.<region>.amazonaws.com". DD_SERVICE_MAPPING
# on the backend app renames it; the domain stays in http.url / apiid tags.
locals {
  rest_api_domain = "${aws_api_gateway_rest_api.this.id}.execute-api.${var.aws_region}.amazonaws.com"
  http_api_domain = replace(aws_apigatewayv2_api.this.api_endpoint, "https://", "")
  dd_service_mapping = join(",", [
    "${local.rest_api_domain}:${var.rest_api_service_name}",
    "${local.http_api_domain}:${var.http_api_service_name}",
  ])
}

# ============================ REST API (v1) =================================

resource "aws_api_gateway_vpc_link" "rest" {
  name        = "${var.name}-rest"
  target_arns = [aws_lb.nlb.arn]
}

resource "aws_api_gateway_rest_api" "this" {
  name = "${var.name}-rest"
  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

resource "aws_api_gateway_resource" "proxy" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "{proxy+}"
}

resource "aws_api_gateway_method" "proxy" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_resource.proxy.id
  http_method   = "ANY"
  authorization = "NONE"
  request_parameters = {
    "method.request.path.proxy" = true
  }
}

resource "aws_api_gateway_integration" "proxy" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.proxy.id
  http_method             = aws_api_gateway_method.proxy.http_method
  type                    = "HTTP_PROXY"
  integration_http_method = "ANY"
  connection_type         = "VPC_LINK"
  connection_id           = aws_api_gateway_vpc_link.rest.id
  uri                     = "http://${aws_lb.nlb.dns_name}/{proxy}"

  request_parameters = {
    "integration.request.path.proxy" = "method.request.path.proxy"

    # --- Required by Datadog (note the single quotes on the static value) ---
    "integration.request.header.x-dd-proxy"                 = "'aws-apigateway'"
    "integration.request.header.x-dd-proxy-request-time-ms" = "context.requestTimeEpoch"
    "integration.request.header.x-dd-proxy-domain-name"     = "context.domainName"
    "integration.request.header.x-dd-proxy-httpmethod"      = "context.httpMethod"
    "integration.request.header.x-dd-proxy-path"            = "context.path"
    "integration.request.header.x-dd-proxy-stage"           = "context.stage"

    # --- Optional: tracer adds account_id / apiid / region tags and a
    #     dd_resource_key ARN that links the span to the AWS resource. ---
    "integration.request.header.x-dd-proxy-account-id" = "context.accountId"
    "integration.request.header.x-dd-proxy-api-id"     = "context.apiId"
    "integration.request.header.x-dd-proxy-region"     = "'${var.aws_region}'"
  }
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  triggers = {
    redeploy = sha1(jsonencode([
      aws_api_gateway_resource.proxy,
      aws_api_gateway_method.proxy,
      aws_api_gateway_integration.proxy,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "test" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = "test"
}

# ============================ HTTP API (v2) =================================

resource "aws_apigatewayv2_vpc_link" "http" {
  name               = "${var.name}-http"
  subnet_ids         = aws_subnet.public[*].id
  security_group_ids = [aws_security_group.app.id]
}

resource "aws_apigatewayv2_api" "this" {
  name          = "${var.name}-http"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "this" {
  api_id             = aws_apigatewayv2_api.this.id
  integration_type   = "HTTP_PROXY"
  integration_method = "ANY"
  connection_type    = "VPC_LINK"
  connection_id      = aws_apigatewayv2_vpc_link.http.id
  integration_uri    = aws_lb_listener.http.arn

  request_parameters = {
    "overwrite:header.x-dd-proxy" = var.http_api_proxy_value
    # v2 requestTimeEpoch is in seconds; tracer wants ms, hence the "000".
    # ($$ is Terraform's escape for a literal $)
    "overwrite:header.x-dd-proxy-request-time-ms" = "$${context.requestTimeEpoch}000"
    "overwrite:header.x-dd-proxy-domain-name"     = "$context.domainName"
    "overwrite:header.x-dd-proxy-httpmethod"      = "$context.httpMethod"
    "overwrite:header.x-dd-proxy-path"            = "$context.path"
    "overwrite:header.x-dd-proxy-stage"           = "$context.stage"

    "overwrite:header.x-dd-proxy-account-id" = "$context.accountId"
    "overwrite:header.x-dd-proxy-api-id"     = "$context.apiId"
    "overwrite:header.x-dd-proxy-region"     = var.aws_region
  }
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.this.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true
}
