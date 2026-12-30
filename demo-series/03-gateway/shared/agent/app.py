"""AgentCore Runtime entrypoint.

This is what gets containerized and deployed to AgentCore Runtime. The
BedrockAgentCoreApp wrapper exposes the standard /invocations and /ping HTTP
endpoints AgentCore expects — you just write the @app.entrypoint function.

Locally:   python app.py           (starts the HTTP server on :8080)
Deployed:  terraform-runtime/      builds the image and creates the runtime
Invoke:    aws bedrock-agentcore invoke-agent-runtime ...
"""

from bedrock_agentcore.runtime import BedrockAgentCoreApp

from gateway_client import run_agent

app = BedrockAgentCoreApp()


@app.entrypoint
def invoke(payload):
    prompt = payload.get("prompt", "What is the status of order ORD-1001?")
    return {"result": run_agent(prompt)}


if __name__ == "__main__":
    app.run()
