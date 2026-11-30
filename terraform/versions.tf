terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    datadog = {
      source  = "DataDog/datadog"
      version = "~> 3.60"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = merge(var.extra_tags, {
      Project = var.name
      Purpose = "dd-trace-java inferred proxy span test"
    })
  }
}

# Credentials come from the DD_API_KEY and DD_APP_KEY environment variables.
provider "datadog" {
  api_url = "https://api.${var.datadog_site}/"
}
