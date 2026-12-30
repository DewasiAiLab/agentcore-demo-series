# Front Door #2 — Claude Code over MCP

The Gateway is a standard MCP server. Claude Code can use the **same** governed
tools the Streamlit agent uses — every target the episodes attached
(`Shop___*`, `ShopMCP___*`).

## Quick start (one command)

```bash
# From any project directory where you want the tools available:
bash demo-series/03-gateway/claude-code/setup.sh
```

This reads the Gateway URL and Cognito credentials from the deployed core Terraform
state, mints a fresh JWT, and writes `.mcp.json` in the current directory.

Then start Claude Code here and run `/mcp` — you should see `agentcore-gateway`
connected and all attached tools listed.

## Manual steps (if you prefer)

```bash
# 1. Export Gateway + Cognito env vars from the deployed core stack:
eval "$(cd demo-series/03-gateway/core/terraform && terraform output -raw agent_env_exports)"

# 2. Install dependencies:
pip install -r demo-series/03-gateway/claude-code/requirements.txt

# 3. Mint a token and write .mcp.json:
python demo-series/03-gateway/claude-code/get_token.py --write

# Or just print it to paste manually:
python demo-series/03-gateway/claude-code/get_token.py
```

## Try it

Once `/mcp` shows `agentcore-gateway` connected:

```
Which customer has spent the most in total? Use the shop tools.
Show me total revenue by product as a bar chart. Use Shop tools.
```

For the FastMCP target (after Phase 2 apply):
```
Use the ShopMCP tools — which products are out of stock?
```

## Notes

- **Token expiry:** Cognito tokens expire after ~1h. Re-run `setup.sh` to refresh.
- **`.mcp.json` is git-ignored** — never commit a file containing a live token.
