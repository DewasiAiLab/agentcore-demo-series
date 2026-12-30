# AgentCore Runtime requires linux/arm64 containers listening on :8080.
# CodeBuild (see terraform-runtime/) builds this on an ARM image and pushes to ECR.
FROM public.ecr.aws/docker/library/python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY cognito_auth.py gateway_client.py app.py ./

EXPOSE 8080
CMD ["python", "app.py"]
