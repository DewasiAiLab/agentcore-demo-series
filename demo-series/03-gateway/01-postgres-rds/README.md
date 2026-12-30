# Episode 2 — Your first real target: query Postgres on RDS

**Learning outcome:** you can put a **Lambda target** behind a Gateway so an agent
queries a real database — and you understand two ways to do it: the **inline
schema** approach (simple, schemas in Terraform) and the **FastMCP server**
approach (production-ready, schemas in Python).


## What we build

![Architecture](./architecture.png)

A small online-shop database on **Aurora Serverless v2** (Postgres), seeded with
`customers`, `products`, `orders`. Two Gateway targets expose the same three tools
(`list_tables`, `describe_table`, `run_select`) in two different ways:

| Target | Approach | Schemas live in |
|--------|----------|----------------|
| `Shop___*` | Inline Lambda — Gateway wraps it in MCP | Terraform `property` blocks |
| `ShopMCP___*` | FastMCP server — Lambda IS the MCP server | Python type hints + docstrings |

Both talk to Aurora over the **RDS Data API** (no VPC, no Postgres driver required).

## Why two approaches?

### Inline Lambda (`lambda_src/db_query.py`)
The Gateway wraps the Lambda in MCP. Tool schemas are declared in Terraform
(`lambda-target` module) as `property` blocks. Simple to start, but the schema
definition is split from the implementation.

### FastMCP server (`mcp_src/server.py`)
The Lambda **is** the MCP server — it handles `tools/list` and `tools/call`
directly. The key idea: add `@mcp.tool()` to any Python function and FastMCP
auto-generates its full JSON Schema from the type hints and docstring. No
`property` blocks in Terraform, no manual schema JSON.

```python
@mcp.tool()
def run_select(sql: str) -> dict:
    """Execute a read-only SELECT query. ...
    Args:
        sql: A SELECT statement, e.g. 'SELECT * FROM orders LIMIT 5'
    """
    ...
```

The Gateway registers it via `mcp_server { endpoint = "..." }` and discovers all
tools automatically at target-registration time. The Function URL uses
`AUTH_TYPE=AWS_IAM` so only the Gateway's IAM role can reach it.

> **Implementation note:** the Lambda handler calls FastMCP's tool dispatch
> (`mcp.list_tools()` / `mcp.call_tool()`) directly rather than running FastMCP's
> built-in ASGI HTTP server — this avoids the task-group and Host-header issues
> that Starlette's streaming HTTP transport has on Lambda's stateless invocation
> model. The `@mcp.tool()` decorator and schema auto-generation are identical.

## Why the Data API (a deliberate teaching choice)

The **RDS Data API** lets the Lambda call Aurora over HTTPS with `boto3` — no VPC
subnets, no security groups, no `psycopg2`. It keeps this episode reproducible on
any machine. Aurora is still in private subnets with no public endpoint; the Data
API is the only access path.

## Run it

> **Deploy `core/` first** — the VPC, Cognito pool, Streamlit UI, and AgentCore
> Runtime all live there. This episode only **adds targets** to the shared Gateway.

```bash
# From the repo root:
cd demo-series/03-gateway/01-postgres-rds/terraform

# Copy and edit the vars file (sets region + name_prefix — required):
cp terraform.tfvars.example terraform.tfvars

terraform init
terraform apply          # seeds Aurora, builds the MCP container image via CodeBuild,
                         # registers the inline Lambda target (Shop___*)
                         # FastMCP target (ShopMCP___*) is opt-in: TF_VAR_enable_mcp_target=true
```

Aurora takes ~3–5 min to create; the seed script runs automatically after.

### Try the agent via Streamlit

Once `core/` is deployed, open the Streamlit URL:

```bash
cd ../../core/terraform && terraform output streamlit_url
```

Log in with the demo user credentials, then ask questions in the chat:

```
What products do we sell and how many are in stock?
Which customer has spent the most in total?
Show me total revenue by product as a bar chart.
```

The agent calls `list_tables` → `describe_table` → writes a `run_select` SQL query
→ answers. It's doing real data analysis through the Gateway.

### Add the FastMCP target live during a demo

The FastMCP Lambda is deployed as part of `terraform apply` above. Register the
Gateway target live (the Lambda is already built — this only creates the Gateway
registration and IAM policy, ~30 seconds):

```bash
TF_VAR_enable_mcp_target=true terraform apply
```

This immediately makes `ShopMCP___*` tools available alongside `Shop___*`.

## Teardown

```bash
# from the repo root: episode 2 first, then core
(cd demo-series/03-gateway/01-postgres-rds/terraform && terraform destroy)
(cd demo-series/03-gateway/core/terraform && terraform destroy)
```

This removes everything created by this episode: Aurora cluster, both Lambdas, ECR
repo, and all Gateway targets. Destroy episodes first, then `core` last.

## Security notes

- **`run_select` is read-only** — guarded to single SELECT statements with an
  least-privilege DB credentials and parameterised queries.
- **Aurora is not public** — private subnets, no `publicly_accessible`. Access is
  only via RDS Data API (IAM + Secrets Manager) or driver from inside the VPC.
- **FastMCP Function URL uses `AUTH_TYPE=AWS_IAM`** — only the Gateway's IAM role
  (which has `lambda:InvokeFunctionUrl`) can reach it. Not publicly callable.

## Cost

Aurora Serverless v2 bills per ACU-hour even at minimum capacity — cents per hour,
not free. Destroy `core` last when you're completely done with all episodes.
