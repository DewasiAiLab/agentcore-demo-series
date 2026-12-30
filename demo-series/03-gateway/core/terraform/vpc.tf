# Shared, production-shaped network. Aurora and App2's backend Lambda live in
# the private subnets; anything internet-facing uses the public subnets.
module "vpc" {
  source      = "../../shared/terraform-modules/vpc"
  name_prefix = var.name_prefix
}
