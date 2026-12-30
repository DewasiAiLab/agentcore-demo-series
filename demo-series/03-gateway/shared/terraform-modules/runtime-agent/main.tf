# Reusable: build a container from an agent source dir (CodeBuild → ECR) and
# deploy it to AgentCore Runtime. Env vars (gateway URL, cognito creds, Anthropic
# key) are passed in by the caller.

terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.0" }
    null    = { source = "hashicorp/null", version = "~> 3.0" }
  }
}

variable "name_prefix" { type = string }
variable "agent_source_dir" { type = string }
variable "environment_variables" {
  type      = map(string)
  default   = {}
  sensitive = true
}
variable "image_tag" {
  type    = string
  default = "latest"
}

# Optional CUSTOM_JWT inbound authorizer. When set, the runtime accepts a user's
# JWT (forwarded by Streamlit), so the agent runs with that user's identity.
variable "authorizer_discovery_url" {
  type    = string
  default = ""
}
variable "authorizer_allowed_clients" {
  type    = list(string)
  default = []
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  region       = data.aws_region.current.region
  runtime_name = replace("${var.name_prefix}_agent", "-", "_")
  ecr_repo     = "${var.name_prefix}-agent"
}

# ---- package source --------------------------------------------------------
data "archive_file" "src" {
  type        = "zip"
  source_dir  = var.agent_source_dir
  output_path = "${path.module}/.build/${var.name_prefix}-agent.zip"
  excludes    = [".venv", "__pycache__", ".env", ".env.example", "run_local.py"]
}

resource "aws_s3_bucket" "src" {
  bucket        = "${var.name_prefix}-agent-src-${local.account_id}"
  force_destroy = true
}
resource "aws_s3_bucket_public_access_block" "src" {
  bucket                  = aws_s3_bucket.src.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_object" "src" {
  bucket = aws_s3_bucket.src.id
  key    = "agent-${data.archive_file.src.output_md5}.zip"
  source = data.archive_file.src.output_path
  etag   = data.archive_file.src.output_md5
}

# ---- ECR -------------------------------------------------------------------
resource "aws_ecr_repository" "agent" {
  name                 = local.ecr_repo
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

# ---- CodeBuild -------------------------------------------------------------
resource "aws_iam_role" "codebuild" {
  name = "${var.name_prefix}-cb-${local.account_id}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "codebuild.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}
resource "aws_iam_role_policy" "codebuild" {
  name = "cb"
  role = aws_iam_role.codebuild.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "*" },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:GetObjectVersion"], Resource = "${aws_s3_bucket.src.arn}/*" },
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken", "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"], Resource = "*" },
    ]
  })
}
resource "aws_codebuild_project" "agent" {
  name         = "${var.name_prefix}-agent-build"
  service_role = aws_iam_role.codebuild.arn
  artifacts { type = "NO_ARTIFACTS" }
  environment {
    compute_type                = "BUILD_GENERAL1_LARGE"
    image                       = "aws/codebuild/amazonlinux2-aarch64-standard:3.0"
    type                        = "ARM_CONTAINER"
    privileged_mode             = true
    image_pull_credentials_type = "CODEBUILD"
    environment_variable {
      name  = "AWS_DEFAULT_REGION"
      value = local.region
    }
    environment_variable {
      name  = "AWS_ACCOUNT_ID"
      value = local.account_id
    }
    environment_variable {
      name  = "IMAGE_REPO_NAME"
      value = aws_ecr_repository.agent.name
    }
    environment_variable {
      name  = "IMAGE_TAG"
      value = var.image_tag
    }
  }
  source {
    type      = "S3"
    location  = "${aws_s3_bucket.src.id}/${aws_s3_object.src.key}"
    buildspec = file("${path.module}/buildspec.yml")
  }
}
resource "null_resource" "build" {
  triggers = { src = data.archive_file.src.output_md5, tag = var.image_tag, proj = aws_codebuild_project.agent.id }
  provisioner "local-exec" {
    command = "${path.module}/scripts/build-image.sh '${aws_codebuild_project.agent.name}' '${local.region}'"
  }
  depends_on = [aws_iam_role_policy.codebuild, aws_s3_object.src]
}

# ---- AgentCore Runtime execution role + runtime ----------------------------
resource "aws_iam_role" "agent" {
  name = "${var.name_prefix}-agent-exec-${local.account_id}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:aws:bedrock-agentcore:${local.region}:${local.account_id}:*" }
      }
    }]
  })
}
resource "aws_iam_role_policy" "agent" {
  name = "agent-exec"
  role = aws_iam_role.agent.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "ECR", Effect = "Allow", Action = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"], Resource = aws_ecr_repository.agent.arn },
      { Sid = "ECRToken", Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Sid = "Logs", Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogGroups", "logs:DescribeLogStreams"], Resource = "arn:aws:logs:${local.region}:${local.account_id}:log-group:/aws/bedrock-agentcore/runtimes/*" },
      { Sid = "XRay", Effect = "Allow", Action = ["xray:PutTraceSegments", "xray:PutTelemetryRecords", "xray:GetSamplingRules", "xray:GetSamplingTargets"], Resource = "*" },
      { Sid = "Metrics", Effect = "Allow", Action = ["cloudwatch:PutMetricData"], Resource = "*", Condition = { StringEquals = { "cloudwatch:namespace" = "bedrock-agentcore" } } },
      { Sid = "Workload", Effect = "Allow", Action = ["bedrock-agentcore:GetWorkloadAccessToken", "bedrock-agentcore:GetWorkloadAccessTokenForJWT", "bedrock-agentcore:GetWorkloadAccessTokenForUserId"], Resource = ["arn:aws:bedrock-agentcore:${local.region}:${local.account_id}:workload-identity-directory/default", "arn:aws:bedrock-agentcore:${local.region}:${local.account_id}:workload-identity-directory/default/workload-identity/*"] },
      { Sid = "BedrockInvoke", Effect = "Allow", Action = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream", "bedrock:Converse", "bedrock:ConverseStream"], Resource = "*" },
    ]
  })
}
resource "aws_bedrockagentcore_agent_runtime" "agent" {
  agent_runtime_name = local.runtime_name
  description        = "Demo series agent — connects to the core Gateway"
  role_arn           = aws_iam_role.agent.arn
  agent_runtime_artifact {
    container_configuration {
      container_uri = "${aws_ecr_repository.agent.repository_url}:${var.image_tag}"
    }
  }
  network_configuration {
    network_mode = "PUBLIC"
  }

  dynamic "authorizer_configuration" {
    for_each = var.authorizer_discovery_url == "" ? [] : [1]
    content {
      custom_jwt_authorizer {
        discovery_url   = var.authorizer_discovery_url
        allowed_clients = var.authorizer_allowed_clients
      }
    }
  }

  environment_variables = var.environment_variables
  depends_on            = [null_resource.build, aws_iam_role_policy.agent]
}

output "runtime_arn" { value = aws_bedrockagentcore_agent_runtime.agent.agent_runtime_arn }
output "runtime_id" { value = aws_bedrockagentcore_agent_runtime.agent.agent_runtime_id }
output "ecr_repository_url" { value = aws_ecr_repository.agent.repository_url }
