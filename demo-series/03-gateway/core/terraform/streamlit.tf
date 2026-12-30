# Front Door #1's UI: a Streamlit app on ECS Fargate + ALB with Cognito
# username/password login. The logged-in user's token is forwarded to the agent.

# A user-password app client on the same pool used for gateway M2M auth.
resource "aws_cognito_user_pool_client" "streamlit_user" {
  name                = "${var.name_prefix}-user"
  user_pool_id        = module.inbound.user_pool_id
  generate_secret     = false
  explicit_auth_flows = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
}

# Random password for the demo user — generated once, stored in state.
resource "random_password" "demo" {
  length           = 16
  special          = true
  override_special = "!@#$"
  min_upper        = 1
  min_lower        = 1
  min_numeric      = 1
  min_special      = 1
}

# A demo user to log in with.
resource "aws_cognito_user" "demo" {
  user_pool_id   = module.inbound.user_pool_id
  username       = "demo"
  message_action = "SUPPRESS"
}

resource "null_resource" "set_demo_password" {
  triggers = {
    user     = aws_cognito_user.demo.id
    password = random_password.demo.bcrypt_hash
  }
  provisioner "local-exec" {
    command = <<-EOT
      aws cognito-idp admin-set-user-password \
        --user-pool-id ${module.inbound.user_pool_id} \
        --username demo \
        --password '${random_password.demo.result}' \
        --permanent --region ${data.aws_region.current.region}
    EOT
  }
  depends_on = [aws_cognito_user.demo]
}

module "streamlit" {
  source              = "../../shared/terraform-modules/streamlit-service"
  name_prefix         = var.name_prefix
  source_dir          = "${path.module}/../../shared/streamlit"
  runtime_arn         = module.agent.runtime_arn
  cognito_client_id   = aws_cognito_user_pool_client.streamlit_user.id
  vpc_id              = module.vpc.vpc_id
  public_subnet_ids   = module.vpc.public_subnet_ids
  private_subnet_ids  = module.vpc.private_subnet_ids
}
