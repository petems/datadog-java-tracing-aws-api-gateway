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

variable "runtime" {
  description = <<-EOT
    Which backend setup to deploy:
      "springboot-corretto" (default): Spring Boot 3 fat jar, embedded Tomcat, Amazon Corretto 21.
      "tomcat-semeru": plain servlet WAR in standalone Apache Tomcat 9 on IBM Semeru (OpenJ9) 17,
                       for the use case of component=tomcat-server on IBM Corporation 17.0.8.1 / openj9-0.40.0.
  EOT
  type        = string
  default     = "springboot-corretto"

  validation {
    condition     = contains(["springboot-corretto", "tomcat-semeru"], var.runtime)
    error_message = "runtime must be \"springboot-corretto\" or \"tomcat-semeru\"."
  }
}

variable "jar_path" {
  description = "Path to the built Spring Boot jar."
  type        = string
  default     = "../app/target/apigw-demo.jar"
}

variable "war_path" {
  description = "runtime = tomcat-semeru only: path to the built servlet WAR (deployed as Tomcat's ROOT webapp)."
  type        = string
  default     = "../app-tomcat/target/apigw-demo.war"
}

variable "semeru_url" {
  description = "runtime = tomcat-semeru only: IBM Semeru (OpenJ9) JDK tarball. Default is 17.0.8.1 / openj9-0.40.0."
  type        = string
  default     = "https://github.com/ibmruntimes/semeru17-binaries/releases/download/jdk-17.0.8.1%2B1_openj9-0.40.0/ibm-semeru-open-jdk_x64_linux_17.0.8.1_1_openj9-0.40.0.tar.gz"

  # Interpolated into the bootstrap shell script, so only allow plain URL characters.
  validation {
    condition     = can(regex("^https://[A-Za-z0-9./_%+~-]+$", var.semeru_url))
    error_message = "semeru_url must be an https URL made of letters, digits and ./_%+~- only."
  }
}

variable "semeru_sha256" {
  description = "runtime = tomcat-semeru only: SHA-256 of the semeru_url tarball. Change it together with semeru_url."
  type        = string
  default     = "27a20fd8e872b12e5d019233f41b634f89b07d02d53a3d9e8570bf49261a066a"

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.semeru_sha256))
    error_message = "semeru_sha256 must be 64 lowercase hex characters."
  }
}

variable "tomcat_version" {
  description = "runtime = tomcat-semeru only: Apache Tomcat version (javax.servlet, so 9.x), from archive.apache.org."
  type        = string
  default     = "9.0.125"

  validation {
    condition     = can(regex("^9\\.0\\.[0-9]+$", var.tomcat_version))
    error_message = "tomcat_version must look like 9.0.N (the app uses javax.servlet)."
  }
}

variable "tomcat_sha512" {
  description = "runtime = tomcat-semeru only: SHA-512 of apache-tomcat-<tomcat_version>.tar.gz. Change it together with tomcat_version."
  type        = string
  default     = "8ade0e83353f9b96ba3780c03c74f3f077b09602e3c3a2071f8e64214a55434a4374e6457443a9a84d8d8427fa184cd956383c7003aae0562839d7994e785f31"

  validation {
    condition     = can(regex("^[0-9a-f]{128}$", var.tomcat_sha512))
    error_message = "tomcat_sha512 must be 128 lowercase hex characters."
  }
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
