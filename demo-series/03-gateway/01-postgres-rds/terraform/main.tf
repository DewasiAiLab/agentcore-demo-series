# =============================================================================
# Episode 2 — creates the Gateway + shop database, then adds the DB query target.
#
# This is the first live deploy in the recording. The core stack (vpc, cognito,
# runtime, streamlit) is already running; this adds everything the agent needs
# to answer questions about real data.
#
# After apply, connect the Runtime to this Gateway:
#   export TF_VAR_gateway_url=$(terraform output -raw gateway_url)
#   cd ../../core/terraform && terraform apply
# =============================================================================

# ---- The Gateway (starts with zero targets; episodes 2, 3, 4 add more) ------
module "gateway" {
  source          = "../../shared/terraform-modules/gateway"
  name            = "${var.name_prefix}-gw"
  description     = "AgentCore Gateway — targets added by each demo"
  discovery_url   = data.terraform_remote_state.core.outputs.cognito_discovery_url
  allowed_clients = data.terraform_remote_state.core.outputs.cognito_allowed_clients
}

# ---- Shared shop database (customers / products / orders) --------------------
module "db" {
  source         = "../../shared/terraform-modules/aurora-postgres"
  name_prefix    = var.name_prefix
  database_name  = "shop"
  engine_version = var.engine_version
  vpc_id         = data.terraform_remote_state.core.outputs.vpc_id
  subnet_ids     = data.terraform_remote_state.core.outputs.private_subnet_ids
}

resource "null_resource" "seed" {
  triggers = {
    cluster = module.db.cluster_arn
    sql     = filemd5("${path.module}/../scripts/seed.sql")
  }

  provisioner "local-exec" {
    command = "${path.module}/../scripts/seed.sh"
    environment = {
      CLUSTER_ARN = module.db.cluster_arn
      SECRET_ARN  = module.db.secret_arn
      DB_NAME     = module.db.database_name
      AWS_REGION  = data.aws_region.current.region
      SQL_FILE    = "${path.module}/../scripts/seed.sql"
    }
  }

  depends_on = [module.db]
}

# ---- DB query Lambda target --------------------------------------------------
module "db_target" {
  source               = "../../shared/terraform-modules/lambda-target"
  target_name          = "Shop"
  gateway_id           = module.gateway.gateway_id
  gateway_arn          = module.gateway.gateway_arn
  gateway_role_name    = module.gateway.gateway_role_name
  lambda_arn           = aws_lambda_function.db_query.arn
  lambda_function_name = aws_lambda_function.db_query.function_name

  tools = [
    {
      name        = "list_tables"
      description = "List all tables in the shop database. No parameters required."
      properties  = []
    },
    {
      name        = "describe_table"
      description = "Get column names and data types for one table."
      properties = [
        { name = "table", type = "string", description = "Name of the table to describe, e.g. 'orders'" }
      ]
    },
    {
      name        = "run_select"
      description = "Execute a read-only SQL SELECT and return rows. Only SELECT is allowed."
      properties = [
        { name = "sql", type = "string", description = "SQL SELECT query, e.g. 'SELECT * FROM orders ORDER BY id DESC LIMIT 5'" }
      ]
    },
  ]
}
