# =============================================================================
# Episode 2b — FastMCP server Lambda: the "proper MCP server" approach.
#
# The Lambda itself implements the MCP protocol (FastMCP + Mangum). Tool schemas
# live in Python type hints and docstrings — no Terraform schema blocks needed.
# The Gateway registers the Lambda Function URL as an mcp_server target and
# discovers all tools automatically via tools/list.
#
# Compare with module.db_target (the inline approach in main.tf):
#   Inline (Shop___*):   schemas in Terraform HCL  →  Gateway wraps Lambda in MCP
#   Here  (ShopMCP___*): schemas in Python          →  Lambda IS the MCP server
#
# To add this target live during a demo (after the Lambda is already deployed):
#   terraform apply -target=aws_bedrockagentcore_gateway_target.mcp_server
# =============================================================================

locals {
  mcp_src_dir   = "${path.module}/../mcp_src"
  mcp_image_tag = "v-${substr(data.archive_file.mcp_src.output_md5, 0, 12)}"
}

# ---- Package source for CodeBuild ------------------------------------------
data "archive_file" "mcp_src" {
  type        = "zip"
  source_dir  = local.mcp_src_dir
  output_path = "${path.module}/.build/mcp-server-src.zip"
}

resource "aws_s3_bucket" "mcp_src" {
  bucket        = "${var.name_prefix}-shop-mcp-src-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "mcp_src" {
  bucket                  = aws_s3_bucket.mcp_src.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_object" "mcp_src" {
  bucket = aws_s3_bucket.mcp_src.id
  key    = "mcp-server-${data.archive_file.mcp_src.output_md5}.zip"
  source = data.archive_file.mcp_src.output_path
  etag   = data.archive_file.mcp_src.output_md5
}

# ---- ECR repo ---------------------------------------------------------------
resource "aws_ecr_repository" "mcp_server" {
  name                 = "${var.name_prefix}-shop-mcp"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

# ---- CodeBuild: build + push container image --------------------------------
resource "aws_iam_role" "mcp_codebuild" {
  name = "${var.name_prefix}-shop-mcp-cb"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "codebuild.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "mcp_codebuild" {
  name = "mcp-cb-policy"
  role = aws_iam_role.mcp_codebuild.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "*" },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:GetObjectVersion"], Resource = "${aws_s3_bucket.mcp_src.arn}/*" },
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken", "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"], Resource = "*" },
    ]
  })
}

resource "aws_codebuild_project" "mcp_server" {
  name         = "${var.name_prefix}-shop-mcp-build"
  service_role = aws_iam_role.mcp_codebuild.arn
  artifacts { type = "NO_ARTIFACTS" }
  environment {
    compute_type                = "BUILD_GENERAL1_LARGE"
    image                       = "aws/codebuild/amazonlinux2-aarch64-standard:3.0"
    type                        = "ARM_CONTAINER"
    privileged_mode             = true
    image_pull_credentials_type = "CODEBUILD"
    environment_variable {
      name  = "AWS_DEFAULT_REGION"
      value = data.aws_region.current.region
    }
    environment_variable {
      name  = "AWS_ACCOUNT_ID"
      value = data.aws_caller_identity.current.account_id
    }
    environment_variable {
      name  = "IMAGE_REPO_NAME"
      value = aws_ecr_repository.mcp_server.name
    }
    environment_variable {
      name  = "IMAGE_TAG"
      value = local.mcp_image_tag
    }
  }
  source {
    type      = "S3"
    location  = "${aws_s3_bucket.mcp_src.id}/${aws_s3_object.mcp_src.key}"
    buildspec = file("${path.module}/mcp_buildspec.yml")
  }
}

resource "null_resource" "mcp_build" {
  triggers = { src = data.archive_file.mcp_src.output_md5, tag = local.mcp_image_tag, proj = aws_codebuild_project.mcp_server.id }
  provisioner "local-exec" {
    command = "${path.module}/../../shared/terraform-modules/runtime-agent/scripts/build-image.sh '${aws_codebuild_project.mcp_server.name}' '${data.aws_region.current.region}'"
  }
  depends_on = [aws_iam_role_policy.mcp_codebuild, aws_s3_object.mcp_src]
}

# ---- Lambda (container image) -----------------------------------------------
resource "aws_iam_role" "mcp_lambda" {
  name = "${var.name_prefix}-shop-mcp-lambda"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "mcp_lambda_basic" {
  role       = aws_iam_role.mcp_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "mcp_lambda_data_api" {
  name = "rds-data-access"
  role = aws_iam_role.mcp_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["rds-data:ExecuteStatement"], Resource = module.db.cluster_arn },
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = module.db.secret_arn },
    ]
  })
}

resource "aws_lambda_function" "mcp_server" {
  function_name = "${var.name_prefix}-shop-mcp"
  role          = aws_iam_role.mcp_lambda.arn
  package_type  = "Image"
  image_uri     = "${aws_ecr_repository.mcp_server.repository_url}:${local.mcp_image_tag}"
  timeout       = 30
  memory_size   = 512
  architectures = ["arm64"]

  environment {
    variables = {
      CLUSTER_ARN = module.db.cluster_arn
      SECRET_ARN  = module.db.secret_arn
      DB_NAME     = module.db.database_name
    }
  }

  depends_on = [null_resource.mcp_build]
}

# Function URL with AWS_IAM auth — only the Gateway's IAM role can call it.
resource "aws_lambda_function_url" "mcp_server" {
  function_name      = aws_lambda_function.mcp_server.function_name
  authorization_type = "AWS_IAM"
}

# ---- Gateway target: mcp_server (not inline Lambda) -------------------------
# Gated by var.enable_mcp_target — the Lambda above is always built so the demo
# apply that flips this flag takes ~30s (no image rebuild, just API calls).

resource "aws_iam_role_policy" "gateway_invoke_mcp_url" {
  count = var.enable_mcp_target ? 1 : 0
  name  = "invoke-shop-mcp-url"
  role  = module.gateway.gateway_role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "lambda:InvokeFunctionUrl"
      Resource = aws_lambda_function.mcp_server.arn
      Condition = { StringEquals = { "lambda:FunctionUrlAuthType" = "AWS_IAM" } }
    }]
  })
}

resource "aws_bedrockagentcore_gateway_target" "mcp_server" {
  count              = var.enable_mcp_target ? 1 : 0
  name               = "ShopMCP"
  gateway_identifier = module.gateway.gateway_id
  description        = "Shop DB via FastMCP — schemas in Python type hints, not Terraform"

  credential_provider_configuration {
    gateway_iam_role {
      service = "lambda"
    }
  }

  target_configuration {
    mcp {
      mcp_server {
        endpoint = "${aws_lambda_function_url.mcp_server.function_url}mcp"
      }
    }
  }

  depends_on = [aws_iam_role_policy.gateway_invoke_mcp_url]
}

output "mcp_server_function_url" { value = aws_lambda_function_url.mcp_server.function_url }
output "mcp_server_endpoint"     { value = "${aws_lambda_function_url.mcp_server.function_url}mcp" }
