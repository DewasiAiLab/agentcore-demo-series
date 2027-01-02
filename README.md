# AgentCore demo series

One AgentCore Gateway, two ways in (a Streamlit agent and Claude Code), and more tools
added episode by episode. From the videos on [Dewasi AI Lab](https://www.youtube.com/@DewasiAILab).

## The whole architecture

![Full architecture of the series](demo-series/03-gateway/architecture.png)

This is the full plan. Notion and the internal backend app are upcoming. For how GitHub sign-in works with the consent portal, see the
[episode 3 diagram](./demo-series/03-gateway/02-github-3lo/README.md).

## Episodes

| Episode | Topic | Status | Video | Code |
|---|---|---|---|---|
| Theory | AgentCore explained: Runtime, Memory, Gateway, Identity | Released | [Watch](https://www.youtube.com/watch?v=VzvUL28oTDc) | Talk only |
| 1 | Build and deploy an agent on AgentCore Runtime | Released | [Watch](https://www.youtube.com/watch?v=QC7lvFFfBgU) | [`sample-agent/`](./sample-agent/) |
| 2 | Gateway, Streamlit and PostgreSQL | Released | [Watch](https://www.youtube.com/watch?v=VhvqcpvAiJA) | [`core/`](./demo-series/03-gateway/core/), [`01-postgres-rds/`](./demo-series/03-gateway/01-postgres-rds/), [`shared/`](./demo-series/03-gateway/shared/) |
| 2.1 | Claude Code through the Gateway | Released | [Watch](https://www.youtube.com/watch?v=5G4HHoU97q4) | [`claude-code/`](./demo-series/03-gateway/claude-code/) |
| 3 | GitHub on behalf of the signed-in user (3LO) | Code ready, video coming soon |  | [`02-github-3lo/`](./demo-series/03-gateway/02-github-3lo/) |
| Later | Notion through a Lambda | Upcoming |  |  |
| Later | An existing app through its OpenAPI spec | Upcoming |  |  |

## Run the episode 1 agent locally

You need Python 3.12 and AWS credentials with access to Amazon Nova Pro in `eu-west-1`.

```bash
cd sample-agent/app/MyAgent
python3.12 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python main.py
```

In a second terminal:

```bash
curl -X POST http://localhost:8080/invocations -H 'Content-Type: application/json' -d '{"prompt": "Hello"}'
```

## Deploying to AgentCore Runtime

The video deploys with the AgentCore CLI. Put your AWS account ID in
`sample-agent/agentcore/aws-targets.json`. The CLI's generated `cdk/` folder is not
included, and deploying from this copy has not been tested.

## Deploy episode 2

```bash
cp demo-series/03-gateway/core/terraform/terraform.tfvars.example             demo-series/03-gateway/core/terraform/terraform.tfvars
cp demo-series/03-gateway/01-postgres-rds/terraform/terraform.tfvars.example  demo-series/03-gateway/01-postgres-rds/terraform/terraform.tfvars
```

Edit both files (region, model provider, name prefix of 26 characters or fewer), then:

```bash
(cd demo-series/03-gateway/core/terraform && terraform init && terraform apply)
(cd demo-series/03-gateway/01-postgres-rds/terraform && terraform init && terraform apply)
(cd demo-series/03-gateway/core/terraform && terraform apply)
```

The last step passes the Gateway URL to the agent. The Streamlit app runs on ECS Fargate
and the database is Aurora Serverless v2 PostgreSQL.

**Demo only.** The Streamlit login is served over plain HTTP and is open to the internet.

The NAT gateway, load balancer, Fargate and Aurora bill while idle. Destroy
`01-postgres-rds` first, then `core`, when you finish.
