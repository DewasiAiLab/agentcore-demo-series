variable "region" {
  description = "AWS region. Must match the core stack's region."
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  type    = string
  default = "shop-e1"
}

variable "engine_version" {
  description = "Aurora PostgreSQL version (Serverless v2 + Data API capable in your region)."
  type        = string
  default     = "16.6"
}

variable "enable_mcp_target" {
  description = <<-EOT
    Register the FastMCP Lambda as a Gateway target (ShopMCP___* tools).
    The Lambda is always built; this flag only controls Gateway registration.

    Demo flow:
      1. terraform apply                               # builds everything, registers Shop___* only
      2. (show inline Lambda tools working)
      3. TF_VAR_enable_mcp_target=true terraform apply # adds ShopMCP___* in ~30s, no rebuild
      4. (show FastMCP tools — contrast with inline)
  EOT
  type        = bool
  default     = false
}
