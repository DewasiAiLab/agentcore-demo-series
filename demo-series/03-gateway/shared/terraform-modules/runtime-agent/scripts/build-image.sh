#!/usr/bin/env bash
# Start a CodeBuild build and wait for it. Args: <project-name> <region>
set -euo pipefail
PROJECT="$1"; REGION="$2"

BUILD_ID=$(aws codebuild start-build --project-name "$PROJECT" --region "$REGION" --query 'build.id' --output text)
echo "CodeBuild $BUILD_ID started; waiting..."
while true; do
  STATUS=$(aws codebuild batch-get-builds --ids "$BUILD_ID" --region "$REGION" --query 'builds[0].buildStatus' --output text)
  case "$STATUS" in
    SUCCEEDED) echo "Build SUCCEEDED"; exit 0 ;;
    FAILED|FAULT|STOPPED|TIMED_OUT) echo "Build $STATUS — see CodeBuild logs for $PROJECT" >&2; exit 1 ;;
    *) sleep 10 ;;
  esac
done
