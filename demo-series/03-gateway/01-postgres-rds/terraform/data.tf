# Read the persistent core stack (Gateway + Cognito). Episodes ADD a target to
# the gateway created in ../../core; they don't create their own gateway.
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

data "terraform_remote_state" "core" {
  backend = "local"
  config = {
    path = "${path.module}/../../core/terraform/terraform.tfstate"
  }
}
