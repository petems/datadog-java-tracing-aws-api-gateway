# --- Datadog side -----------------------------------------------------------
#
# 1. A dedicated API key for the Agent on the test box (revoked on destroy).
# 2. A 100% retention filter for this env, so every test span is indexed and
#    findable via Trace Explorer and the Spans API (scripts/verify.sh), not
#    just in the 15-minute Live Search window.
#
# The AWS integration is NOT required: the inferred API Gateway span is built
# entirely by the Java tracer from headers API Gateway injects.

resource "datadog_api_key" "agent" {
  name = "${var.name}-agent"
}

resource "datadog_apm_retention_filter" "test_env" {
  name        = "${var.name} - keep all spans"
  rate        = "1.0"
  filter_type = "spans-sampling-processor"
  enabled     = true

  filter {
    query = "env:${var.dd_env}"
  }
}

# The Agent reads its key from SSM at boot, so it never sits in user data.
resource "aws_ssm_parameter" "dd_api_key" {
  name  = "/${var.name}/dd-api-key"
  type  = "SecureString"
  value = datadog_api_key.agent.key
}
