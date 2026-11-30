variable "name" {
  description = "Prefix for all resources."
  type        = string
  default     = "java-apigw-test"
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile. Leave null to use AWS_PROFILE / the default credential chain."
  type        = string
  default     = null
}

variable "datadog_site" {
  description = "Datadog site, e.g. datadoghq.com, datadoghq.eu, us5.datadoghq.com."
  type        = string
  default     = "datadoghq.com"
}

variable "dd_env" {
  description = "Datadog env tag for the app (also used for the retention filter)."
  type        = string
  default     = "apigw-test"
}

variable "dd_service" {
  type    = string
  default = "java-apigw-demo"
}

variable "dd_java_agent_version" {
  description = "dd-trace-java version. Inferred proxy spans need 1.56.0 or later."
  type        = string
  default     = "1.69.1"
}

variable "http_api_proxy_value" {
  description = <<-EOT
    Value sent as x-dd-proxy by the HTTP API (v2). The tracer accepts both
    "aws-httpapi" (produces an aws.httpapi span) and "aws-apigateway" (what the
    public docs currently show for v2, produces an aws.apigateway span).
  EOT
  type        = string
  default     = "aws-httpapi"
}

variable "jar_path" {
  description = "Path to the built Spring Boot jar."
  type        = string
  default     = "../app/target/apigw-demo.jar"
}

variable "extra_tags" {
  description = "Extra tags for every AWS resource (e.g. tags your account's governance policy requires)."
  type        = map(string)
  default     = {}
}

variable "rest_api_service_name" {
  description = "Friendly Datadog service name for the REST API (v1) inferred span."
  type        = string
  default     = "java-apigw-rest-gateway"
}

variable "http_api_service_name" {
  description = "Friendly Datadog service name for the HTTP API (v2) inferred span."
  type        = string
  default     = "java-apigw-http-gateway"
}
