# GitHub episode: the sign-in (Cognito) and the Gateway. The GitHub credential,
# consent portal and target are created by hand, see ../README.md.
# Needs no VPC, database or other episode.

provider "aws" {
  region = "us-east-1"
}

variable "consent_portal_url" {
  description = "Leave empty on the first apply. Set it once the consent portal exists."
  type        = string
  default     = ""
}

module "inbound" {
  source      = "../../shared/terraform-modules/cognito-inbound"
  name_prefix = "github-demo"

  enable_browser_login = true
  browser_callback_urls = concat(
    ["http://localhost:8080/callback"],
    var.consent_portal_url == "" ? [] : ["${trimsuffix(var.consent_portal_url, "/")}/callback"],
  )
}

module "gateway" {
  source          = "../../shared/terraform-modules/gateway"
  name            = "github-demo-gw"
  discovery_url   = module.inbound.discovery_url
  allowed_clients = [module.inbound.web_client_id]
}

resource "random_password" "demo" {
  length           = 16
  override_special = "!@#$"
  min_upper        = 1
  min_lower        = 1
  min_numeric      = 1
  min_special      = 1
}

resource "aws_cognito_user" "demo" {
  user_pool_id = module.inbound.user_pool_id
  username     = "demo"
  password     = random_password.demo.result
}

output "client_id" { value = module.inbound.web_client_id }
output "client_secret" {
  value     = module.inbound.web_client_secret
  sensitive = true
}
output "discovery_url" { value = module.inbound.discovery_url }
output "demo_password" {
  value     = random_password.demo.result
  sensitive = true
}
output "gateway_url" { value = module.gateway.gateway_url }
