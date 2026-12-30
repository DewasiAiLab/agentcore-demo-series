variable "region" {
  type    = string
  default = "us-east-1"
}

variable "name_prefix" {
  type    = string
  default = "acdemo"
}

variable "anthropic_api_key" {
  description = "Required when model_provider=anthropic. Leave empty when using Bedrock."
  type        = string
  sensitive   = true
  default     = ""
}

variable "model_provider" {
  description = "Model provider: 'anthropic' (direct API key) or 'bedrock' (AWS native, no API key needed)."
  type        = string
  default     = "anthropic"
  validation {
    condition     = contains(["anthropic", "bedrock"], var.model_provider)
    error_message = "model_provider must be 'anthropic' or 'bedrock'."
  }
}

variable "bedrock_model_id" {
  description = "Bedrock model ID used when model_provider=bedrock. Defaults to Amazon Nova Pro (no SCP restrictions)."
  type        = string
  default     = "eu.amazon.nova-pro-v1:0"
}

variable "anthropic_model_id" {
  type    = string
  default = "claude-sonnet-4-5-20250929"
}

variable "gateway_url" {
  description = "Optional manual override. Normally left empty — core reads the URL automatically from episode 2's terraform state."
  type        = string
  default     = ""
}

variable "prompt_mode" {
  description = <<-EOT
    Controls the agent system prompt for the demo.
      inline  (default) — includes schema hints in the prompt; needed because the
                          inline Lambda target has coarse MCP schemas.
      mcp               — lean generic prompt; FastMCP tool docstrings carry the
                          schema context so the prompt doesn't need to repeat it.
    Switch when enabling enable_mcp_target=true in episode 2:
      TF_VAR_prompt_mode=mcp terraform apply
  EOT
  type    = string
  default = "inline"
  validation {
    condition     = contains(["inline", "mcp"], var.prompt_mode)
    error_message = "prompt_mode must be 'inline' or 'mcp'."
  }
}

