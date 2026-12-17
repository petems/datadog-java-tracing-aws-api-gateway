output "rest_api_url" {
  description = "REST API (v1) endpoint for the demo."
  value       = "${aws_api_gateway_stage.test.invoke_url}/hello"
}

output "rest_api_domain" {
  description = "Domain of the REST API (v1)."
  value       = local.rest_api_domain
}

output "http_api_url" {
  description = "HTTP API (v2) endpoint for the demo."
  value       = "${aws_apigatewayv2_api.this.api_endpoint}/hello"
}

output "http_api_domain" {
  description = "Domain of the HTTP API (v2)."
  value       = local.http_api_domain
}

output "instance_id" {
  value = aws_instance.app.id
}

output "dd_env" {
  value = var.dd_env
}

output "dd_service" {
  value = var.dd_service
}

output "datadog_site" {
  value = var.datadog_site
}

output "http_api_span_name" {
  description = "Operation name the tracer gives the HTTP API inferred span."
  value       = var.http_api_proxy_value == "aws-httpapi" ? "aws.httpapi" : "aws.apigateway"
}

output "rest_api_service" {
  value = var.rest_api_service_name
}

output "http_api_service" {
  value = var.http_api_service_name
}

output "runtime" {
  value = var.runtime
}
