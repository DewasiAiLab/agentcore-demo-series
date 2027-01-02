# GitHub on behalf of the signed-in user (3LO)

Connect GitHub to an AgentCore Gateway and use it from Claude Code. Each user connects their own GitHub account and sees only what that account can access.

![GitHub 3LO through AgentCore Gateway](architecture.png)

**Inbound** checks who you are. **Outbound** uses your own GitHub access.

```text
 Claude Code ── Cognito token ──▶ Gateway ── your GitHub token ──▶ GitHub
      │                              │
      └─▶ Cognito (sign in)          └─▶ Token vault (one GitHub token per user)
```

## Two ways to use it

The Gateway, GitHub target and per-user tokens are the same. Only the front door changes.

| | Claude Code | Your own frontend app (Streamlit or similar) |
|---|---|---|
| Covered here | Full steps below | How it works; the app is not included |
| Users get | Gateway URL, client ID and secret | Only the app's URL |
| Connecting GitHub | Once, in the consent portal | In the portal, or an Authorize button in your app |
| Secrets | Entered on the user's machine | Stay on your server |

```mermaid
flowchart LR
    CC[Claude Code] -->|MCP URL and user token| GW[AgentCore Gateway]
    U[User] --> APP[Your frontend app]
    APP -->|user token| AG[Agent on AgentCore Runtime]
    AG -->|same user token| GW
    GW --> V[(Token vault)]
    GW -->|that user's GitHub token| GH[GitHub]
    P[Consent portal] -->|saves each user's GitHub token| V
```

### If you have a frontend app

```mermaid
sequenceDiagram
    actor U as User
    participant A as Your app
    participant R as Agent on Runtime
    participant G as Gateway
    participant H as GitHub
    U->>A: Sign in with Cognito
    U->>A: List my repositories
    A->>R: Prompt and user token
    R->>G: Tool call with the same user token
    G->>H: Call with that user's GitHub token
    H-->>U: Repositories, back through the app
```

Your app needs to:
- Sign users in with the same Cognito user pool, and have its client ID allowed on the Gateway.
- Pass the **user's Cognito token** all the way to the Gateway, not a machine token. Configure Runtime to hand the `Authorization` header to your agent.
- Get GitHub connected, in one of two ways:
  - **Consent portal:** send users to the portal URL once. No extra code.
  - **In your app:** set the target's default return URL to your app, show the authorization link as a button, and call `CompleteResourceTokenAuth` when the user returns. No portal or `demo-idp` needed.

A target has one return URL, so choose one of the two.

## Before you start

You need an AWS account with a non-root user, Terraform, the AWS CLI, Claude Code and a GitHub account. Everything is in `us-east-1`. You don't need any other episode, a VPC or a database.

Never commit or show client secrets, passwords or Terraform state.

## 1. Create Cognito and the Gateway

```bash
cd terraform
terraform init
terraform apply
```

Note these values:

```bash
terraform output -raw client_id
terraform output -raw discovery_url
terraform output -raw gateway_url
terraform output -raw client_secret    # keep private
terraform output -raw demo_password    # password of user "demo", keep private
```

## 2. Create the GitHub OAuth App

1. GitHub > Settings > Developer settings > OAuth Apps > **New OAuth App**.
2. **Homepage URL:** your repository URL.
3. **Authorization callback URL:** `https://example.com/auth` for now.
4. Generate a client secret.

## 3. Add two credentials

In the AWS console: AgentCore > Identity > **Outbound Auth** > **Add OAuth client**.

| Name | Provider | Values | Purpose |
|---|---|---|---|
| `demo-github` | **GitHub** | OAuth App client ID and secret | Lets AgentCore get GitHub tokens |
| `demo-idp` | **Custom** | `client_id`, `client_secret`, `discovery_url` from step 1 | Signs you in to the consent portal |

Copy the callback URL shown by `demo-github` into the OAuth App's **Authorization callback URL**.

## 4. Create the consent portal

1. AgentCore > Gateways > `github-demo-gw` > **Create Consent Portal**.
2. IdP credential provider `demo-idp`, scope `openid`, **Create default role**.
3. Wait for **ACTIVE** and copy the portal URL.
4. Register it in Cognito, without a trailing slash:

```bash
terraform apply -var consent_portal_url=<portal-url>
```

## 5. Add the GitHub target

Gateways > `github-demo-gw` > **Add target**.

| Field | Value |
|---|---|
| Name | `github` |
| Type | REST API, inline OpenAPI schema |
| Schema | Contents of [github-openapi.json](github-openapi.json) |
| Outbound auth | `demo-github` |
| Grant type | **Authorization code (3LO)** |
| Scopes | `read:user` and `repo` |
| Default return URL | `<portal-url>/connect/callback` |

`repo` also allows writing to private repositories, although these tools only read.

## 6. Connect GitHub

Open the portal URL, sign in as `demo`, click **Connect** next to GitHub and approve.

```mermaid
sequenceDiagram
    actor U as You
    participant P as Consent portal
    participant C as Cognito
    participant H as GitHub
    participant V as Token vault
    U->>P: Open the portal
    P->>C: Sign in (demo-idp)
    U->>P: Connect
    P->>H: Ask for access (demo-github)
    U->>H: Approve
    H-->>P: Back to the portal
    P->>V: Save your GitHub token
```

## 7. Use it from Claude Code

```bash
claude mcp add --transport http --client-id <client-id> --client-secret --callback-port 8080 github-demo <gateway-url>
claude
```

Run `/mcp`, sign in to `github-demo`, then ask: *list my GitHub repositories using github-demo*.

```mermaid
sequenceDiagram
    actor U as You
    participant CC as Claude Code
    participant G as Gateway
    participant V as Token vault
    participant H as GitHub
    U->>CC: List my repositories
    CC->>G: Tool call with your Cognito token
    G->>V: Get your GitHub token
    G->>H: GET /user/repos
    H-->>U: Your repositories
```

## Troubleshooting

| Problem | Check |
|---|---|
| `redirect_mismatch` at sign-in | You ran step 4.4 with the exact portal URL |
| 401 or 403 from the Gateway | The `client_id` matches the one in `claude mcp add` |
| GitHub rejects the redirect | The OAuth App callback is the one from `demo-github` |
| Nothing to connect in the portal | The target's grant type is Authorization code |
| Authorization needed in Claude Code | Connect GitHub in the portal, then ask again |
| Organisation repositories missing | Grant the OAuth App access to the organisation on GitHub |

## Clean up

1. Delete the GitHub target, the consent portal, its IAM role and policies, and both credentials.
2. Run `terraform destroy` in `terraform`.
3. Run `claude mcp remove github-demo`.
4. Delete the GitHub OAuth App.

For production use, narrow the Gateway's IAM role and create a login for each user.
