"""Fetch a machine-to-machine (M2M) bearer token from Amazon Cognito.

This is the OAuth 2.0 client-credentials flow: the agent is a confidential
client that swaps its client_id/secret for a short-lived JWT access token. That
token is what the AgentCore Gateway validates on every MCP request (inbound auth).
"""

import os
import requests


def get_bearer_token() -> str:
    token_url = os.environ["COGNITO_TOKEN_URL"]
    client_id = os.environ["COGNITO_CLIENT_ID"]
    client_secret = os.environ["COGNITO_CLIENT_SECRET"]
    scopes = os.environ.get("COGNITO_SCOPES", "")

    resp = requests.post(
        token_url,
        data={
            "grant_type": "client_credentials",
            "client_id": client_id,
            "client_secret": client_secret,
            "scope": scopes,
        },
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        timeout=30,
    )
    resp.raise_for_status()
    return resp.json()["access_token"]


if __name__ == "__main__":
    # Handy for the demo: print a token to prove the auth leg works on its own.
    print(get_bearer_token())
