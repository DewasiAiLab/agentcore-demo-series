# Reusable Aurora Serverless v2 (PostgreSQL), reachable TWO ways on purpose:
#   • RDS Data API (enable_http_endpoint) — used by the episode 2 query Lambda over
#     HTTPS, no VPC, no driver. Simple and reproducible.
#   • a normal Postgres driver from inside the VPC — used by App2's backend, the
#     "genuine production" path. A security group (output db_security_group_id)
#     gates that access; callers add their own ingress rule to it.
#
# Credentials are RDS-managed in Secrets Manager (manage_master_user_password).
# Nothing sensitive is in Terraform state beyond the secret ARN.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "name_prefix" { type = string }
variable "database_name" {
  type    = string
  default = "appdb"
}
variable "master_username" {
  type    = string
  default = "dbadmin"
}
variable "engine_version" {
  description = "Aurora PostgreSQL version (must support Serverless v2 + Data API in your region)."
  type        = string
  default     = "16.6"
}
variable "min_capacity" {
  type    = number
  default = 0.5
}
variable "max_capacity" {
  type    = number
  default = 2
}
variable "vpc_id" {
  description = "VPC the cluster lives in (for the driver-access security group)."
  type        = string
}
variable "subnet_ids" {
  description = "Private subnet IDs for the DB subnet group."
  type        = list(string)
}

resource "aws_db_subnet_group" "this" {
  name       = "${var.name_prefix}-subnets"
  subnet_ids = var.subnet_ids
}

# Security group for driver (5432) access. Ingress rules are added by callers
# (e.g. App2 allows its Lambda's SG) to avoid a circular module dependency.
resource "aws_security_group" "db" {
  name        = "${var.name_prefix}-db-sg"
  description = "Aurora driver access"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name_prefix}-db-sg" }
}

resource "aws_rds_cluster" "this" {
  cluster_identifier = "${var.name_prefix}-aurora"
  engine             = "aurora-postgresql"
  engine_version     = var.engine_version
  engine_mode        = "provisioned"

  database_name               = var.database_name
  master_username             = var.master_username
  manage_master_user_password = true

  enable_http_endpoint   = true # RDS Data API
  storage_encrypted      = true
  skip_final_snapshot    = true
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]

  serverlessv2_scaling_configuration {
    min_capacity = var.min_capacity
    max_capacity = var.max_capacity
  }
}

resource "aws_rds_cluster_instance" "this" {
  identifier         = "${var.name_prefix}-aurora-1"
  cluster_identifier = aws_rds_cluster.this.id
  instance_class     = "db.serverless"
  engine             = aws_rds_cluster.this.engine
  engine_version     = aws_rds_cluster.this.engine_version
}

output "cluster_arn" { value = aws_rds_cluster.this.arn }
output "secret_arn" { value = aws_rds_cluster.this.master_user_secret[0].secret_arn }
output "database_name" { value = var.database_name }
output "endpoint" { value = aws_rds_cluster.this.endpoint }
output "port" { value = aws_rds_cluster.this.port }
output "db_security_group_id" { value = aws_security_group.db.id }
