# --- Backend: one EC2 instance running the Java app + Datadog Agent ---------
#
# Topology:
#   API Gateway (REST v1 + HTTP v2) -> VPC Link -> internal NLB :80 -> EC2 :8080
#
# The instance has no inbound rule from the internet (only from inside the VPC),
# so nothing reaches the app except through API Gateway.
# Shell access is via SSM Session Manager.

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  vpc_cidr = "10.42.0.0/16"
  azs      = slice(data.aws_availability_zones.available.names, 0, 2)
}

resource "aws_vpc" "this" {
  cidr_block           = local.vpc_cidr
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
}

resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(local.vpc_cidr, 8, count.index)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true # outbound only: Agent -> Datadog, downloads
  tags                    = { Name = "${var.name}-public-${count.index}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "app" {
  name   = "${var.name}-app"
  vpc_id = aws_vpc.this.id

  ingress {
    description = "App port from NLB / VPC Link (inside VPC only)"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [local.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- App artifact -----------------------------------------------------------

resource "aws_s3_bucket" "artifacts" {
  bucket_prefix = "${var.name}-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

locals {
  tomcat_semeru = var.runtime == "tomcat-semeru"
  artifact_path = local.tomcat_semeru ? var.war_path : var.jar_path
}

resource "aws_s3_object" "jar" {
  bucket = aws_s3_bucket.artifacts.id
  key    = local.tomcat_semeru ? "apigw-demo.war" : "apigw-demo.jar"
  source = local.artifact_path
  # source_hash, not etag: S3 uses multipart upload for the jar, so its etag never equals the MD5
  source_hash = filemd5(local.artifact_path)
}

# --- IAM --------------------------------------------------------------------

resource "aws_iam_role" "app" {
  name = "${var.name}-ec2"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "app" {
  name = "artifacts-and-dd-key"
  role = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.artifacts.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = aws_ssm_parameter.dd_api_key.arn
      },
    ]
  })
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.name}-ec2"
  role = aws_iam_role.app.name
}

# --- Instance ---------------------------------------------------------------

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "app" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t3.small"
  subnet_id              = aws_subnet.public[0].id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.app.name

  metadata_options {
    http_tokens = "required"
  }

  # runtime picks the bootstrap script; both get the same variables (extra ones are ignored).
  user_data = templatefile(
    "${path.module}/${local.tomcat_semeru ? "user_data_tomcat_semeru.sh.tftpl" : "user_data.sh.tftpl"}", {
      aws_region            = var.aws_region
      dd_api_key_param      = aws_ssm_parameter.dd_api_key.name
      dd_site               = var.datadog_site
      dd_env                = var.dd_env
      dd_service            = var.dd_service
      dd_java_agent_version = var.dd_java_agent_version
      dd_service_mapping    = local.dd_service_mapping
      jar_s3_uri            = "s3://${aws_s3_bucket.artifacts.id}/${aws_s3_object.jar.key}"
      war_s3_uri            = "s3://${aws_s3_bucket.artifacts.id}/${aws_s3_object.jar.key}"
      war_md5               = filemd5(local.artifact_path)
      semeru_url            = var.semeru_url
      semeru_sha256         = var.semeru_sha256
      tomcat_sha512         = var.tomcat_sha512
      tomcat_version        = var.tomcat_version
      tomcat_major          = split(".", var.tomcat_version)[0]
  })
  # Rebuild the box when the jar or bootstrap script changes.
  user_data_replace_on_change = true

  tags = { Name = var.name }
  # default_tags don't reach EBS volumes created with the instance
  volume_tags = merge(var.extra_tags, { Name = var.name, Project = var.name })

  depends_on = [aws_iam_role_policy.app, aws_s3_object.jar]
}

# --- Internal NLB (target for both VPC Links) -------------------------------

resource "aws_lb" "nlb" {
  name               = "${var.name}-nlb"
  internal           = true
  load_balancer_type = "network"
  subnets            = aws_subnet.public[*].id
}

resource "aws_lb_target_group" "app" {
  name        = "${var.name}-tg"
  port        = 8080
  protocol    = "TCP"
  vpc_id      = aws_vpc.this.id
  target_type = "instance"

  health_check {
    protocol = "HTTP"
    path     = "/health"
    port     = "8080"
  }
}

resource "aws_lb_target_group_attachment" "app" {
  target_group_arn = aws_lb_target_group.app.arn
  target_id        = aws_instance.app.id
  port             = 8080
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.nlb.arn
  port              = 80
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
