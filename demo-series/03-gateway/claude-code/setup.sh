#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_TF="$SCRIPT_DIR/../core/terraform"

if [ ! -f "$CORE_TF/terraform.tfstate" ]; then
  echo "Error: core stack not deployed yet — no terraform.tfstate found at $CORE_TF"
  exit 1
fi

echo "Reading Gateway config from core Terraform outputs..."
eval "$(terraform -chdir="$CORE_TF" output -raw agent_env_exports)"

# ----------------------------------------------------------
# Create and activate a Python virtual environment
# ----------------------------------------------------------
VENV_DIR="$SCRIPT_DIR/.venv"

if [ ! -d "$VENV_DIR" ]; then
  echo "Creating Python virtual environment..."
  
  if command -v python3.12 >/dev/null 2>&1; then
    python3.12 -m venv "$VENV_DIR"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -m venv "$VENV_DIR"
  else
    echo "Error: Python 3 not found"
    exit 1
  fi
fi

# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"

echo "Using Python: $(which python)"
echo "Using Pip: $(which pip)"

echo "Upgrading pip..."
python -m pip install --upgrade pip >/dev/null

echo "Installing dependencies..."
python -m pip install -q -r "$SCRIPT_DIR/requirements.txt"

echo "Minting Cognito token and writing .mcp.json..."
python "$SCRIPT_DIR/get_token.py" --write

echo ""
echo "Ready. Start Claude Code in this directory, then:"
echo "  /mcp          — verify 'agentcore-gateway' is connected"
echo "  /mcp          — see all Shop___*, ShopMCP___* tools listed"
echo ""
echo "Try asking:"
echo '  "Which customer has spent the most? Use the shop tools."'