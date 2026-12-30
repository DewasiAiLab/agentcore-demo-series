# Reusable Lambda gateway target: registers a Lambda as a set of MCP tools and
# wires the permissions both directions:
#   • allow the Gateway service to invoke the Lambda (resource policy)
#   • allow the Gateway's role to call lambda:InvokeFunction (identity policy)
#
# tools is a list of { name, description }. The declared input schema is coarse
# (object + description) — the Lambda reads args defensively. See CONCEPTS.md for
# why, and how to use richer JSON Schemas via boto3 if you need strict typing.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "target_name" { type = string }
variable "gateway_id" { type = string }
variable "gateway_arn" { type = string }
variable "gateway_role_name" { type = string }
variable "lambda_arn" { type = string }
variable "lambda_function_name" { type = string }
variable "tools" {
  description = "List of { name, description, properties? } exposed as MCP tools."
  type = list(object({
    name        = string
    description = string
    properties = optional(list(object({
      name        = string
      type        = string
      description = optional(string, "")
      required    = optional(bool, true)
    })), [])
  }))
}

# Let the Gateway service invoke the function.
resource "aws_lambda_permission" "gateway" {
  statement_id  = "AllowInvokeFromAgentCoreGateway"
  action        = "lambda:InvokeFunction"
  function_name = var.lambda_function_name
  principal     = "bedrock-agentcore.amazonaws.com"
  source_arn    = var.gateway_arn
}

# Let the Gateway's role call the function.
resource "aws_iam_role_policy" "invoke" {
  name = "invoke-${var.target_name}"
  role = var.gateway_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["lambda:InvokeFunction"]
      Resource = var.lambda_arn
    }]
  })
}

resource "aws_bedrockagentcore_gateway_target" "this" {
  name               = var.target_name
  gateway_identifier = var.gateway_id
  description        = "${var.target_name} tools"

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = var.lambda_arn

        tool_schema {
          dynamic "inline_payload" {
            for_each = var.tools
            content {
              name        = inline_payload.value.name
              description = inline_payload.value.description
              input_schema {
                type        = "object"
                description = inline_payload.value.description
                dynamic "property" {
                  for_each = try(inline_payload.value.properties, [])
                  content {
                    name        = property.value.name
                    type        = property.value.type
                    description = try(property.value.description, "")
                    required    = try(property.value.required, true)
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  depends_on = [aws_iam_role_policy.invoke]
}

output "target_id" { value = aws_bedrockagentcore_gateway_target.this.target_id }
