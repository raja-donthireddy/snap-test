#!/bin/bash
# Auto-detect environment and launch Platform MCP server
# Dev container: runs the local process (auto-detected via /app/platform-mcp)
# Host: runs via the Docker image

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$SCRIPT_DIR/.env" ] && set -a && source "$SCRIPT_DIR/.env" && set +a

if [ -d /app/platform-mcp ]; then
    # Dev container (auto-detected)
    export PYTHONPATH="/app/platform-mcp"
    exec python /app/platform-mcp/servers/server.py
else
    # Docker
    # Mount the host working directory at the same path so Claude can pass absolute
    # host paths directly — no /workspace translation needed.
    HOST_CWD="$(pwd)"
    docker rm -f procode_cc_platform_mcp 2>/dev/null || true
    exec docker run -i --rm --name procode_cc_platform_mcp \
        -v "$HOST_CWD:$HOST_CWD" \
        -e SNAPLOGIC_BASE_URL -e SNAPLOGIC_API_USER -e SNAPLOGIC_API_PASS \
        -e PYTHONPATH=/app/platform-mcp \
        ghcr.io/snap-developers/sl-procode:latest \
        /app/platform-mcp/servers/server.py
fi
