# Reusable INBOUND auth for an AgentCore Gateway: a Cognito user pool with a
# machine-to-machine (client-credentials / 2LO) app client. The agent or app
# swaps client_id+secret for a JWT and presents it to the Gateway.
#
# This is the *inbound* leg (caller -> Gateway) and is the same across every
# episode. The *outbound* leg (Gateway -> a third-party service) is where 2LO vs
# 3LO to GitHub/Slack/etc. lives — see the oauth-credential-provider module.

terraform {
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.0" }
  }
}

variable "name_prefix" { type = string }

variable "scopes" {
  description = "Custom scope names exposed by the resource server."
  type        = list(string)
  default     = ["read", "write"]
}

variable "enable_browser_login" {
  description = "Add an app client for browser sign-in (authorization code), needed for per-user OAuth."
  type        = bool
  default     = false
}

variable "browser_callback_urls" {
  description = "Allowed callback URLs of the browser app client."
  type        = list(string)
  default     = ["http://localhost:8080/callback"]
}

resource "random_id" "suffix" { byte_length = 4 }

locals {
  suffix             = random_id.suffix.hex
  resource_server_id = "${var.name_prefix}-api"
  domain             = "${var.name_prefix}-${local.suffix}"
  scoped             = [for s in var.scopes : "${local.resource_server_id}/${s}"]
}

data "aws_region" "current" {}

resource "aws_cognito_user_pool" "this" {
  name = "${var.name_prefix}-pool-${local.suffix}"
}

resource "aws_cognito_user_pool_domain" "this" {
  domain       = local.domain
  user_pool_id = aws_cognito_user_pool.this.id
}

resource "aws_cognito_resource_server" "this" {
  identifier   = local.resource_server_id
  name         = "${var.name_prefix} API"
  user_pool_id = aws_cognito_user_pool.this.id

  dynamic "scope" {
    for_each = var.scopes
    content {
      scope_name        = scope.value
      scope_description = "${scope.value} access"
    }
  }
}

resource "aws_cognito_user_pool_client" "m2m" {
  name         = "${var.name_prefix}-m2m-${local.suffix}"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret                      = true
  allowed_oauth_flows                  = ["client_credentials"]
  allowed_oauth_flows_user_pool_client = true
  supported_identity_providers         = ["COGNITO"]
  allowed_oauth_scopes                 = local.scoped

  depends_on = [aws_cognito_resource_server.this]
}

resource "aws_cognito_user_pool_client" "web" {
  count        = var.enable_browser_login ? 1 : 0
  name         = "${var.name_prefix}-web-${local.suffix}"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret                      = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  supported_identity_providers         = ["COGNITO"]
  callback_urls                        = var.browser_callback_urls
}

output "web_client_id" { value = one(aws_cognito_user_pool_client.web[*].id) }
output "web_client_secret" {
  value     = one(aws_cognito_user_pool_client.web[*].client_secret)
  sensitive = true
}

output "discovery_url" {
  value = "https://cognito-idp.${data.aws_region.current.region}.amazonaws.com/${aws_cognito_user_pool.this.id}/.well-known/openid-configuration"
}
output "allowed_clients" {
  value = concat([aws_cognito_user_pool_client.m2m.id], aws_cognito_user_pool_client.web[*].id)
}
output "client_id" { value = aws_cognito_user_pool_client.m2m.id }
output "client_secret" {
  value     = aws_cognito_user_pool_client.m2m.client_secret
  sensitive = true
}
output "token_url" {
  value = "https://${aws_cognito_user_pool_domain.this.domain}.auth.${data.aws_region.current.region}.amazoncognito.com/oauth2/token"
}
output "scope_string" { value = join(" ", local.scoped) }
output "user_pool_id" { value = aws_cognito_user_pool.this.id }
