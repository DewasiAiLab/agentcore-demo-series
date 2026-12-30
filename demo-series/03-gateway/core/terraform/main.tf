# =============================================================================
# CORE — deployed once, persists across all demos.
#
# Creates the shared plumbing every demo needs:
#   • cognito-inbound : the M2M (and Streamlit user) identity
#   • vpc             : networking for Aurora + App2 Lambda
#   • runtime-agent   : AgentCore Runtime (Front Door #1's brain)
#   • streamlit-service : the chat UI on ECS Fargate + ALB
#
# The Gateway URL is read automatically from episode 2's state once that stack is
# deployed. No manual TF_VAR_gateway_url export needed — just re-run:
#   terraform apply
# =============================================================================

data "aws_region" "current" {}

# Read the Gateway URL from episode 2's state once it exists.
# defaults = {} handles the case where episode 2 hasn't been applied yet.
data "terraform_remote_state" "demo1" {
  # Skipped on the first deploy, before episode 2 has any state.
  count   = fileexists("${path.module}/../../01-postgres-rds/terraform/terraform.tfstate") ? 1 : 0
  backend = "local"
  config  = { path = "${path.module}/../../01-postgres-rds/terraform/terraform.tfstate" }
  defaults = {
    gateway_url = ""
  }
}

locals {
  # Prefer the URL from episode 2 state; fall back to the explicit var override.
  _d1_gateway_url = try(data.terraform_remote_state.demo1[0].outputs.gateway_url, "")
  gateway_url     = local._d1_gateway_url != "" ? local._d1_gateway_url : var.gateway_url
  # gateway_url = ""

  # System prompt variants — switch with TF_VAR_prompt_mode
  _chart_instruction = "When asked for a chart, graph, pie or bar chart: give a one-sentence summary then output ONLY this JSON (nothing after the closing brace): {\"chart\": {\"type\": \"bar\", \"title\": \"Total Sales\", \"data\": [{\"label\": \"Product A\", \"value\": 100.00}]}} — replace type with bar/pie/line and fill in real data."

  _prompts = {
    # inline: schema hints needed because inline Lambda has coarse MCP schemas
    inline = "You are a helpful assistant with access to a shop database (tables: customers, products, orders). Use describe_table to learn column names, then run_select to query. For order prices JOIN orders with products on product_id=id and multiply price_usd by quantity. For customer names JOIN with customers on customer_id=id. Never invent data. ${local._chart_instruction}"

    # mcp: lean prompt — FastMCP tool docstrings already carry full schema context
    mcp = "You are a helpful assistant with access to a shop database. Use the available tools to answer questions. Never invent data. ${local._chart_instruction}"
  }

  system_prompt = local._prompts[var.prompt_mode]
}

module "inbound" {
  source      = "../../shared/terraform-modules/cognito-inbound"
  name_prefix = var.name_prefix
}
