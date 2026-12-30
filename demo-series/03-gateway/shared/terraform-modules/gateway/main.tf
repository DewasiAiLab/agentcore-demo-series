# Reusable AgentCore Gateway: an MCP server with CUSTOM_JWT inbound auth. Creates
# the Gateway plus its execution role (the identity the Gateway uses to reach
# targets). Lambda-invoke permissions are attached by the lambda-target module.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "name" { type = string }
variable "description" {
  type    = string
  default = "AgentCore Gateway"
}
variable "discovery_url" { type = string }
variable "allowed_clients" { type = list(string) }
variable "supported_versions" {
  type    = list(string)
  default = ["2025-03-26", "2025-06-18", "2025-11-25"]
}

resource "aws_iam_role" "gateway" {
  name = "${var.name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "gateway" {
  role       = aws_iam_role.gateway.name
  policy_arn = "arn:aws:iam::aws:policy/BedrockAgentCoreFullAccess"
}

resource "aws_bedrockagentcore_gateway" "this" {
  name        = var.name
  description = var.description
  role_arn    = aws_iam_role.gateway.arn

  authorizer_type = "CUSTOM_JWT"
  authorizer_configuration {
    custom_jwt_authorizer {
      discovery_url   = var.discovery_url
      allowed_clients = var.allowed_clients
    }
  }

  protocol_type = "MCP"
  protocol_configuration {
    mcp {
      supported_versions = var.supported_versions
    }
  }

  depends_on = [aws_iam_role_policy_attachment.gateway]
}

output "gateway_id" { value = aws_bedrockagentcore_gateway.this.gateway_id }
output "gateway_arn" { value = aws_bedrockagentcore_gateway.this.gateway_arn }
output "gateway_url" { value = aws_bedrockagentcore_gateway.this.gateway_url }
output "gateway_role_name" { value = aws_iam_role.gateway.name }
output "gateway_role_arn" { value = aws_iam_role.gateway.arn }
