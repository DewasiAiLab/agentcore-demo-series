"""Front Door #2 — mint a Cognito token and print (or write) a Claude Code MCP config.

Usage (interactive — paste output into .mcp.json):
    eval "$(cd ../core/terraform && terraform output -raw agent_env_exports)"
    python get_token.py

Usage (scripted — write directly to .mcp.json in the current directory):
    python get_token.py --write

Tokens expire in ~1h. Re-run to refresh.
"""

import argparse
import json
import os
import sys

import requests


def get_token() -> str:
    resp = requests.post(
        os.environ["COGNITO_TOKEN_URL"],
        data={
            "grant_type": "client_credentials",
            "client_id": os.environ["COGNITO_CLIENT_ID"],
            "client_secret": os.environ["COGNITO_CLIENT_SECRET"],
            "scope": os.environ.get("COGNITO_SCOPES", ""),
        },
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        timeout=30,
    )
    resp.raise_for_status()
    return resp.json()["access_token"]


def build_config(token: str) -> dict:
    base_url = os.environ["GATEWAY_URL"].rstrip("/")
    mcp_url = base_url if base_url.endswith("/mcp") else f"{base_url}/mcp"
    return {
        "mcpServers": {
            "agentcore-gateway": {
                "type": "http",
                "url": mcp_url,
                "headers": {"Authorization": f"Bearer {token}"},
            }
        }
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true",
                        help="Write config directly to .mcp.json instead of printing")
    args = parser.parse_args()

    for var in ("COGNITO_TOKEN_URL", "COGNITO_CLIENT_ID", "COGNITO_CLIENT_SECRET", "GATEWAY_URL"):
        if not os.environ.get(var):
            print(f"Error: ${var} is not set.", file=sys.stderr)
            print("Run: eval \"$(cd ../core/terraform && terraform output -raw agent_env_exports)\"",
                  file=sys.stderr)
            sys.exit(1)

    token = get_token()
    config = build_config(token)

    if args.write:
        with open(".mcp.json", "w") as f:
            json.dump(config, f, indent=2)
        print(".mcp.json written — start Claude Code here and run /mcp")
        print("Token expires in ~1h. Re-run setup.sh to refresh.")
    else:
        print("\nPaste into .mcp.json (or run with --write to do it automatically):\n")
        print(json.dumps(config, indent=2))
