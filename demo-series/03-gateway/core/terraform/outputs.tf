# Cognito (used by episode 2 to create the Gateway, and by agents to authenticate)
output "cognito_token_url" { value = module.inbound.token_url }
output "cognito_client_id" { value = module.inbound.client_id }
output "cognito_client_secret" {
  value     = module.inbound.client_secret
  sensitive = true
}
output "cognito_scopes"          { value = module.inbound.scope_string }
output "cognito_discovery_url"   { value = module.inbound.discovery_url }
output "cognito_allowed_clients" { value = module.inbound.allowed_clients }
output "region"                  { value = var.region }

# Shared network (used by episode 2 Aurora)
output "vpc_id"             { value = module.vpc.vpc_id }
output "private_subnet_ids" { value = module.vpc.private_subnet_ids }
output "public_subnet_ids"  { value = module.vpc.public_subnet_ids }

# Front door #1 (Streamlit on ECS Fargate + ALB / Runtime)
output "runtime_arn"   { value = module.agent.runtime_arn }
output "streamlit_url"       { value = module.streamlit.service_url }
output "streamlit_image_tag" { value = module.streamlit.image_tag }
output "streamlit_demo_password" {
  value     = random_password.demo.result
  sensitive = true
}
output "streamlit_login" {
  value = "user: demo  /  run: terraform output -raw streamlit_demo_password"
}

# For local agents + Claude Code: one-shot env exports.
# GATEWAY_URL is read from episode 2 state automatically once that stack is deployed.
output "agent_env_exports" {
  sensitive = true
  value = join("\n", [
    "export GATEWAY_URL='${local.gateway_url}'",
    "export COGNITO_TOKEN_URL='${module.inbound.token_url}'",
    "export COGNITO_CLIENT_ID='${module.inbound.client_id}'",
    "export COGNITO_CLIENT_SECRET='${module.inbound.client_secret}'",
    "export COGNITO_SCOPES='${module.inbound.scope_string}'",
  ])
}
