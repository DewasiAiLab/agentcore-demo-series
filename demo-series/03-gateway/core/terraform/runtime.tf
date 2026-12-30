# The agent on AgentCore Runtime — Front Door #1's brain. It connects to the
# core Gateway (M2M) and uses whatever tools the episodes have attached. A
# CUSTOM_JWT authorizer lets Streamlit invoke it with the signed-in user's token.
module "agent" {
  source           = "../../shared/terraform-modules/runtime-agent"
  name_prefix      = var.name_prefix
  agent_source_dir = "${path.module}/../../shared/agent"

  environment_variables = {
    GATEWAY_URL           = local.gateway_url
    COGNITO_TOKEN_URL     = module.inbound.token_url
    COGNITO_CLIENT_ID     = module.inbound.client_id
    COGNITO_CLIENT_SECRET = module.inbound.client_secret
    COGNITO_SCOPES        = module.inbound.scope_string
    MODEL_PROVIDER        = var.model_provider
    ANTHROPIC_API_KEY     = var.anthropic_api_key
    ANTHROPIC_MODEL_ID    = var.anthropic_model_id
    BEDROCK_MODEL_ID      = var.bedrock_model_id
    AGENT_SYSTEM_PROMPT   = local.system_prompt
  }

  # Accept both the M2M client and the Streamlit user client as inbound callers.
  authorizer_discovery_url   = module.inbound.discovery_url
  authorizer_allowed_clients = [module.inbound.client_id, aws_cognito_user_pool_client.streamlit_user.id]
}
