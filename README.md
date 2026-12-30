# AgentCore demo series

One AgentCore Gateway, two ways in (a Streamlit agent and Claude Code), and more tools
added episode by episode. From the videos on [Dewasi AI Lab](https://www.youtube.com/@DewasiAILab).

## The whole architecture

![Full architecture of the series](demo-series/03-gateway/architecture.png)

This is the full plan. GitHub, Notion and the internal backend app are upcoming.

## Episodes

| Episode | Topic | Status | Video | Code |
|---|---|---|---|---|
| Theory | AgentCore explained: Runtime, Memory, Gateway, Identity | Released | [Watch](https://www.youtube.com/watch?v=VzvUL28oTDc) | Talk only |
| 1 | Build and deploy an agent on AgentCore Runtime | Released | [Watch](https://www.youtube.com/watch?v=QC7lvFFfBgU) | [`sample-agent/`](./sample-agent/) |
| 2 | Gateway, Streamlit and PostgreSQL | Upcoming |  |  |
| 2.1 | Claude Code through the Gateway | Upcoming |  |  |
| Later | GitHub on behalf of the signed-in user (3LO) | Upcoming |  |  |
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

AWS resources cost money. Delete them when you finish.
