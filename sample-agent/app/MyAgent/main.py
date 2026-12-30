import logging
import os

from bedrock_agentcore.runtime import BedrockAgentCoreApp
from strands import Agent
from strands.models import BedrockModel

app = BedrockAgentCoreApp()
logger = logging.getLogger(__name__)

MODEL_ID = "eu.amazon.nova-pro-v1:0"
BEDROCK_KEY = os.getenv("AWS_BEARER_TOKEN_BEDROCK")  # set in .env.local for local dev
SYSTEM_PROMPT = "You are a helpful assistant powered by Amazon Nova Pro. Answer questions concisely."


@app.entrypoint
def handle(payload, context):
    prompt = payload.get("prompt")
    if not prompt:
        return {"error": "missing or empty 'prompt'"}

    logger.info("Using model: %s", MODEL_ID)
    model = BedrockModel(
        model_id=MODEL_ID,
        region_name="eu-west-1",
    )

    agent = Agent(model=model, system_prompt=SYSTEM_PROMPT)
    response = agent(prompt)
    return {"response": str(response)}


if __name__ == "__main__":
    app.run()
