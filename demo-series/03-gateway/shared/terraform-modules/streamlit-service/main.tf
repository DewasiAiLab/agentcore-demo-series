# Reusable: build the Streamlit container (CodeBuild → ECR) and run it on ECS
# Fargate behind an internet-facing ALB. ALB supports WebSocket upgrades;
# App Runner does not.

terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.0" }
    null    = { source = "hashicorp/null", version = "~> 3.0" }
  }
}

variable "name_prefix"        { type = string }
variable "source_dir"         { type = string }
variable "runtime_arn"        { type = string }
variable "cognito_client_id"  { type = string }
variable "vpc_id"             { type = string }
variable "public_subnet_ids"  { type = list(string) }
variable "private_subnet_ids" { type = list(string) }

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
  # Tag derived from source content hash — changes whenever Dockerfile/app.py/etc change.
  image_tag  = "v-${substr(data.archive_file.src.output_md5, 0, 12)}"
}

# ---- source -> S3 -> CodeBuild -> ECR --------------------------------------
data "archive_file" "src" {
  type        = "zip"
  source_dir  = var.source_dir
  output_path = "${path.module}/.build/${var.name_prefix}-streamlit.zip"
  excludes    = ["__pycache__"]
}
resource "aws_s3_bucket" "src" {
  bucket        = "${var.name_prefix}-st-src-${local.account_id}"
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
  key    = "streamlit-${data.archive_file.src.output_md5}.zip"
  source = data.archive_file.src.output_path
  etag   = data.archive_file.src.output_md5
}
resource "aws_ecr_repository" "streamlit" {
  name                 = "${var.name_prefix}-streamlit"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}
resource "aws_iam_role" "codebuild" {
  name = "${var.name_prefix}-st-cb-${local.account_id}"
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
resource "aws_codebuild_project" "streamlit" {
  name         = "${var.name_prefix}-streamlit-build"
  service_role = aws_iam_role.codebuild.arn
  artifacts { type = "NO_ARTIFACTS" }
  environment {
    compute_type                = "BUILD_GENERAL1_SMALL"
    image                       = "aws/codebuild/amazonlinux2-x86_64-standard:5.0"
    type                        = "LINUX_CONTAINER"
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
      value = aws_ecr_repository.streamlit.name
    }
    environment_variable {
      name  = "IMAGE_TAG"
      value = local.image_tag
    }
  }
  source {
    type      = "S3"
    location  = "${aws_s3_bucket.src.id}/${aws_s3_object.src.key}"
    buildspec = file("${path.module}/buildspec.yml")
  }
}
resource "null_resource" "build" {
  triggers = { src = data.archive_file.src.output_md5 }
  provisioner "local-exec" {
    command = "${path.module}/scripts/build-image.sh '${aws_codebuild_project.streamlit.name}' '${local.region}'"
  }
  depends_on = [aws_iam_role_policy.codebuild, aws_s3_object.src]
}

# ---- IAM: ECS execution role (pull ECR + write logs) -----------------------
resource "aws_iam_role" "execution" {
  name = "${var.name_prefix}-st-exec-${local.account_id}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}
resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# ---- IAM: ECS task role (call AgentCore Runtime) ---------------------------
resource "aws_iam_role" "task" {
  name = "${var.name_prefix}-st-task-${local.account_id}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}
resource "aws_iam_role_policy" "task" {
  name = "invoke-runtime"
  role = aws_iam_role.task.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["bedrock-agentcore:InvokeAgentRuntime"]
      Resource = ["${var.runtime_arn}", "${var.runtime_arn}/*"]
    }]
  })
}

# ---- Security Groups -------------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-alb"
  description = "Streamlit ALB: HTTP inbound from internet"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "task" {
  name        = "${var.name_prefix}-st-task"
  description = "Streamlit ECS task: port 8080 from ALB only"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---- ALB -------------------------------------------------------------------
resource "aws_lb" "this" {
  name               = "${var.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids
}

resource "aws_lb_target_group" "this" {
  name        = "${var.name_prefix}-st-tg"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    path                = "/_stcore/health"
    matcher             = "200"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 30
    timeout             = 10
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}

# ---- ECS -------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  name              = "/ecs/${var.name_prefix}-streamlit"
  retention_in_days = 7
}

resource "aws_ecs_cluster" "this" {
  name = "${var.name_prefix}-streamlit"
}

resource "aws_ecs_task_definition" "this" {
  family                   = "${var.name_prefix}-streamlit"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([{
    name  = "streamlit"
    image = "${aws_ecr_repository.streamlit.repository_url}:${local.image_tag}"
    portMappings = [{ containerPort = 8080, protocol = "tcp" }]
    environment = [
      { name = "AWS_REGION",        value = local.region },
      { name = "RUNTIME_ARN",       value = var.runtime_arn },
      { name = "COGNITO_CLIENT_ID", value = var.cognito_client_id },
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.this.name
        "awslogs-region"        = local.region
        "awslogs-stream-prefix" = "streamlit"
      }
    }
  }])

  depends_on = [null_resource.build]
}

resource "aws_ecs_service" "this" {
  name            = "${var.name_prefix}-streamlit"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.this.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.this.arn
    container_name   = "streamlit"
    container_port   = 8080
  }

  depends_on = [aws_lb_listener.http]
}

# ---- Outputs ---------------------------------------------------------------
output "service_url" { value = "http://${aws_lb.this.dns_name}" }
output "image_tag"   { value = local.image_tag }
