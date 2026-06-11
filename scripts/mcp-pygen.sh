#!/bin/bash
# Auto-detect environment and launch pygen MCP server
# Dev container: runs the local process (auto-detected via /app/pygen)
# Host: runs via the Docker image

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$SCRIPT_DIR/.env" ] && set -a && source "$SCRIPT_DIR/.env" && set +a

if [ -d /app/pygen ]; then
    # Dev container (auto-detected)
    exec python -W ignore -m pygen.core.agents.mcp.server --rag_type CHROMA
else
    # Docker — only pass AWS credentials when Bedrock embeddings are requested
    AWS_ARGS=""
    if [ "${CLAUDE_CODE_USE_BEDROCK:-}" = "1" ]; then
        AWS_ARGS="-e AWS_ACCESS_KEY_ID -e AWS_SECRET_ACCESS_KEY -e AWS_REGION"
    fi
    docker rm -f procode_cc_pygen_mcp 2>/dev/null || true
    exec docker run -i --rm --name procode_cc_pygen_mcp \
        $AWS_ARGS \
        -e PYTHONWARNINGS=ignore \
        ghcr.io/snap-developers/sl-procode:latest \
        -W ignore -m pygen.core.agents.mcp.server --rag_type CHROMA
fi
