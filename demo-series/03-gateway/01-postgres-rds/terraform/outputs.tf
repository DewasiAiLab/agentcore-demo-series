# Gateway coordinates — episodes 2, 3, 4 read these via terraform_remote_state.
output "gateway_id"        { value = module.gateway.gateway_id }
output "gateway_arn"       { value = module.gateway.gateway_arn }
output "gateway_url"       { value = module.gateway.gateway_url }
output "gateway_role_name" { value = module.gateway.gateway_role_name }

# Shared "shop" database — a later episode reads these.
output "db_cluster_arn"       { value = module.db.cluster_arn }
output "db_secret_arn"        { value = module.db.secret_arn }
output "db_name"              { value = module.db.database_name }
output "db_endpoint"          { value = module.db.endpoint }
output "db_port"              { value = module.db.port }
output "db_security_group_id" { value = module.db.db_security_group_id }

output "target_tools" {
  value = ["Shop___list_tables", "Shop___describe_table", "Shop___run_select"]
}
