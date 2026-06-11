#!/bin/bash
# install.sh - SnapLogic Pro Code setup and management
#
# Usage:
#   ./install.sh vscode    # VS Code Dev Container setup
#   ./install.sh docker    # CLI + Docker setup
#   ./install.sh global    # Install skill + MCP globally
#   ./install.sh update    # Pull latest image
#   ./install.sh mode      # Show current mode (vscode|docker)
#   ./install.sh version   # Show version
#   ./install.sh help      # Show help

set -e

# Configuration
REGISTRY="ghcr.io/snap-developers"
IMAGE_NAME="sl-procode"
FULL_IMAGE="${REGISTRY}/${IMAGE_NAME}:latest"
TOKEN_FILE="$HOME/.procode-token"

WORK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Source .env if it exists (so credential checks work)
[ -f "$WORK_DIR/.env" ] && source "$WORK_DIR/.env"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

print_status() { echo -e "${GREEN}==>${NC} $1"; }
print_warning() { echo -e "${YELLOW}Warning:${NC} $1"; }
print_error() { echo -e "${RED}Error:${NC} $1"; }

# --- Shared helpers ---

check_docker() {
    if ! command -v docker &>/dev/null; then
        print_error "Docker not found"
        echo ""
        echo "Install Docker:"
        echo "  macOS:  brew install --cask docker"
        echo "  Linux:  sudo apt install -y docker.io"
        exit 1
    fi
    if ! docker info &>/dev/null; then
        print_error "Docker is not running. Start Docker Desktop and try again."
        exit 1
    fi
}

check_claude_cli() {
    if ! command -v claude &>/dev/null; then
        print_warning "Claude Code CLI not found. Install it before running claude:"
        echo "  npm install -g @anthropic-ai/claude-code"
    fi
}

ensure_env() {
    if [ -f "$WORK_DIR/.env" ]; then
        print_status ".env file exists"
    else
        cp "$WORK_DIR/.env.example" "$WORK_DIR/.env"
        print_status "Created .env from .env.example — edit it with your credentials"
    fi
}

check_credentials() {
    local has_errors=false
    local use_bedrock="${1:-}"

    if [ "$use_bedrock" = "--bedrock" ]; then
        if [ -z "$AWS_ACCESS_KEY_ID" ] || [ -z "$AWS_SECRET_ACCESS_KEY" ]; then
            print_error "AWS credentials not set (required for --bedrock)"
            echo "  Add AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_REGION to .env"
            has_errors=true
        fi
    fi
    if [ -z "$SNAPLOGIC_BASE_URL" ] || [ -z "$SNAPLOGIC_API_USER" ] || [ -z "$SNAPLOGIC_API_PASS" ]; then
        print_error "SnapLogic platform credentials not set"
        echo "  Required for platform MCP server (pipeline operations, Snaplex management)"
        has_errors=true
    fi

    if [ "$has_errors" = true ]; then
        echo ""
        echo "Set up credentials first:"
        echo "  cp .env.example .env"
        echo "  # Edit .env with your credentials"
        exit 1
    fi
}

install_slpy_wrapper() {
    mkdir -p "$HOME/.local/bin"
    ln -sf "$WORK_DIR/scripts/slpy" "$HOME/.local/bin/slpy"
    print_status "Installed slpy CLI wrapper to ~/.local/bin/slpy"
    if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
        print_warning "~/.local/bin is not in your PATH. Add this to ~/.zshrc (or ~/.bash_profile):"
        echo '  export PATH="$HOME/.local/bin:$PATH"'
    fi
}

# Ensure CLAUDE_CODE_USE_BEDROCK is set or removed in .env based on the --bedrock flag.
# The dev container passes .env in via --env-file, so this controls auth there.
set_bedrock_in_env() {
    local use_bedrock="$1"
    local env_file="$WORK_DIR/.env"
    [ -f "$env_file" ] || return 0
    # Remove any existing CLAUDE_CODE_USE_BEDROCK line (commented or not)
    local tmp
    tmp=$(mktemp)
    grep -vE '^\s*#?\s*CLAUDE_CODE_USE_BEDROCK=' "$env_file" > "$tmp"
    if [ "$use_bedrock" = "--bedrock" ]; then
        echo "CLAUDE_CODE_USE_BEDROCK=1" >> "$tmp"
        print_status "Set CLAUDE_CODE_USE_BEDROCK=1 in .env (Bedrock)"
    else
        print_status "Ensured CLAUDE_CODE_USE_BEDROCK is unset in .env (Anthropic default)"
    fi
    mv "$tmp" "$env_file"
}

# Pin the Sonnet 4.6 model (1M context) using the provider-correct id format.
# Default (Anthropic subscription/API): claude-sonnet-4-6 — 1M is the default there.
# Bedrock: us.anthropic.claude-sonnet-4-6[1m] — the [1m] suffix opts into 1M context.
set_model_in_settings() {
    local settings_file="$1"
    local use_bedrock="$2"
    local model
    if [ "$use_bedrock" = "--bedrock" ]; then
        model="us.anthropic.claude-sonnet-4-6[1m]"
    else
        model="claude-sonnet-4-6"
    fi
    MODEL="$model" USE_BEDROCK="$use_bedrock" python3 - "$settings_file" <<'PYTHON'
import json, os, sys
settings_file = sys.argv[1]
model = os.environ["MODEL"]
use_bedrock = os.environ.get("USE_BEDROCK", "") == "--bedrock"
os.makedirs(os.path.dirname(os.path.abspath(settings_file)), exist_ok=True)
try:
    with open(settings_file) as f:
        s = json.load(f)
except (FileNotFoundError, json.JSONDecodeError):
    s = {}
s["model"] = model
# On the default (non-Bedrock) path, strip any Bedrock artifacts left over from a
# previous --bedrock install so switching back produces a clean Anthropic state.
if not use_bedrock and "env" in s:
    for k in ("CLAUDE_CODE_USE_BEDROCK", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_REGION"):
        s["env"].pop(k, None)
    if not s["env"]:
        del s["env"]
with open(settings_file, "w") as f:
    json.dump(s, f, indent=2)
print(f"  model: {model}")
PYTHON
}

inject_aws_env_to_claude_settings() {
    local settings_file="$1"
    local is_global="$2"  # "global" when writing to ~/.claude/settings.json
    python3 - "$settings_file" "$is_global" <<'PYTHON'
import json, os, sys

settings_file = sys.argv[1]
is_global = sys.argv[2] == "global"
backup_path = os.path.expanduser("~/.claude/procode-settings-backup.json")

def prompt(msg):
    # Fall back to a safe default when no controlling terminal is available
    # (e.g. run non-interactively / in CI) instead of crashing on /dev/tty.
    try:
        with open("/dev/tty") as tty:
            sys.stdout.write(msg)
            sys.stdout.flush()
            return tty.readline().strip().lower()
    except OSError:
        print(msg + "[no TTY — defaulting to N]")
        return "n"

work_dir = os.environ.get("WORK_DIR", os.getcwd())
env_file = os.path.join(work_dir, ".env")

if not os.path.exists(env_file):
    print("  .env not found, skipping AWS env injection")
    sys.exit(0)

# Parse .env
env_vars = {}
with open(env_file) as f:
    for line in f:
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        env_vars[key.strip()] = value.strip()

aws_keys = ["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_REGION"]
aws_env = {k: env_vars[k] for k in aws_keys if k in env_vars}

if not aws_env:
    print("  No AWS credentials found in .env, skipping")
    sys.exit(0)

settings = {}
os.makedirs(os.path.dirname(os.path.abspath(settings_file)), exist_ok=True)
try:
    with open(settings_file) as f:
        settings = json.load(f)
except (FileNotFoundError, json.JSONDecodeError):
    settings = {}

current_env = settings.get("env", {})

if is_global:
    # For global settings: prompt once for all absent keys, prompt per-key for conflicts
    absent_keys = [k for k in aws_env if k not in current_env]
    conflict_keys = [k for k in aws_env if k in current_env and current_env[k] != aws_env[k]]
    same_keys = [k for k in aws_env if k in current_env and current_env[k] == aws_env[k]]

    keys_to_write = list(same_keys)

    if absent_keys:
        answer = prompt(f"  Write AWS credentials ({', '.join(absent_keys)}) to {settings_file}? [Y/n] ")
        if answer in ("", "y"):
            keys_to_write.extend(absent_keys)
        else:
            print(f"  Skipped: {', '.join(absent_keys)}")

    for key in conflict_keys:
        answer = prompt(f"  {key} is already set in {settings_file}, overwrite with value from .env? [y/N] ")
        if answer == "y":
            keys_to_write.append(key)
        else:
            print(f"  Skipped: {key}")

    backup = {}
    try:
        with open(backup_path) as f:
            backup = json.load(f)
    except (FileNotFoundError, json.JSONDecodeError):
        backup = {}

    for key in keys_to_write:
        backup[f"env.{key}"] = current_env.get(key)  # None if was absent

    with open(backup_path, "w") as f:
        json.dump(backup, f, indent=2)

else:
    # For settings.local.json: silent for absent/same, prompt per-key for conflicts
    keys_to_write = []
    for key, value in aws_env.items():
        if current_env.get(key) == value:
            pass  # already correct, skip
        elif key not in current_env:
            keys_to_write.append(key)
        else:
            answer = prompt(f"  {key} is already set in {settings_file}, overwrite with value from .env? [y/N] ")
            if answer == "y":
                keys_to_write.append(key)
            else:
                print(f"  Skipped: {key}")

if not keys_to_write:
    print("  No changes made.")
    sys.exit(0)

if "env" not in settings:
    settings["env"] = {}
for key in keys_to_write:
    settings["env"][key] = aws_env[key]

with open(settings_file, "w") as f:
    json.dump(settings, f, indent=2)

print(f"  AWS credentials written to {settings_file}: {', '.join(keys_to_write)}")
PYTHON
}

register_mcp_server() {
    local name="$1"
    local script="$2"
    if claude mcp add "$name" -s user -- bash "$script" 2>/dev/null; then
        print_status "Registered MCP server: $name"
    else
        claude mcp remove "$name" -s user 2>/dev/null || true
        claude mcp add "$name" -s user -- bash "$script"
        print_status "Updated MCP server: $name"
    fi
}

pull_image() {
    # Set PROCODE_SKIP_PULL=1 to install against a locally-built image instead of
    # pulling from the registry (useful for local image builds, offline, or CI).
    if [ "${PROCODE_SKIP_PULL:-}" = "1" ]; then
        print_warning "PROCODE_SKIP_PULL=1 — skipping image pull (using local image)"
        return 0
    fi
    if ! docker pull "$FULL_IMAGE"; then
        echo ""
        print_error "Failed to pull image: $FULL_IMAGE"
        echo ""
        echo "This usually means your GitHub account does not have read access to the"
        echo "GitHub Container Registry package (ghcr.io/snap-developers/sl-procode)."
        echo ""
        echo "To get access, ask a repo admin to grant you package read permissions:"
        echo "  https://github.com/orgs/snap-developers/packages/container/sl-procode/settings"
        echo ""
        echo "Once access is granted, re-run this script."
        exit 1
    fi
}

ghcr_login() {
    if grep -q "ghcr.io" ~/.docker/config.json 2>/dev/null; then
        print_status "Already logged in to GitHub Container Registry"
    elif [ -f "$TOKEN_FILE" ]; then
        print_status "Using saved GitHub token"
        GHCR_TOKEN=$(cat "$TOKEN_FILE")
        print_status "Logging in to GitHub Container Registry..."
        echo "$GHCR_TOKEN" | docker login ghcr.io -u "$(echo "$GHCR_TOKEN" | cut -c1-8)" --password-stdin
    else
        echo "You need a GitHub token (one-time setup)."
        echo ""
        echo "To create one:"
        echo "  1. Go to: github.com → Settings → Developer settings"
        echo "     → Personal access tokens → Tokens (classic)"
        echo "  2. Click 'Generate new token (classic)'"
        echo "  3. Name: procode, Expiration: No expiration"
        echo "  4. Select scope: read:packages (only this one)"
        echo "  5. Click 'Generate token' and copy it"
        echo ""
        read -p "Paste your GitHub token: " -s GHCR_TOKEN
        echo ""

        # Login to GitHub Container Registry
        print_status "Logging in to GitHub Container Registry..."
        if echo "$GHCR_TOKEN" | docker login ghcr.io -u "$(echo "$GHCR_TOKEN" | cut -c1-8)" --password-stdin; then
            # Save only after successful login
            echo "$GHCR_TOKEN" > "$TOKEN_FILE"
            chmod 600 "$TOKEN_FILE"
            print_status "Token saved to $TOKEN_FILE"
        else
            print_error "Login failed. Check your token and try again."
            exit 1
        fi
    fi
}

# --- Setup commands ---

cmd_vscode() {
    local use_bedrock=""
    for arg in "$@"; do [ "$arg" = "--bedrock" ] && use_bedrock="--bedrock"; done

    print_status "Setting up for VS Code Dev Container..."
    check_docker
    echo ""
    ghcr_login
    echo ""
    print_status "Pulling latest image..."
    pull_image
    echo ""
    ensure_env
    check_credentials "$use_bedrock"
    echo "vscode" > "$WORK_DIR/.procode-mode"

    # Dev container auth is driven by .env (passed via --env-file in devcontainer.json).
    # The --bedrock flag toggles CLAUDE_CODE_USE_BEDROCK there; default leaves it unset
    # so the Claude Code extension uses the Anthropic subscription (login in-extension).
    echo ""
    set_bedrock_in_env "$use_bedrock"

    echo ""
    print_status "Configuring Claude Code model..."
    set_model_in_settings "$WORK_DIR/.claude/settings.local.json" "$use_bedrock"

    echo ""
    print_status "Setup complete!"
    echo ""
    echo "Next steps:"
    echo "  1. Open this repo in VS Code"
    echo "  2. If prompted to install the 'Dev Containers' extension → Install it"
    echo "  3. Click 'Reopen in Container' when prompted"
    echo "     (or: Cmd+Shift+P → 'Dev Containers: Reopen in Container')"
    if [ -z "$use_bedrock" ]; then
        echo ""
        echo "Claude Code auth: open Claude Code in the container. If it doesn't prompt you,"
        echo "  type /login to sign in with your Anthropic account."
        echo "  To use AWS Bedrock instead: ./install.sh vscode --bedrock"
    fi
}

cmd_docker() {
    local use_bedrock=""
    for arg in "$@"; do [ "$arg" = "--bedrock" ] && use_bedrock="--bedrock"; done

    print_status "Setting up for CLI + Docker..."
    check_docker
    check_claude_cli
    check_credentials "$use_bedrock"
    echo ""
    ghcr_login

    echo ""
    print_status "Pulling image..."
    pull_image

    echo ""
    install_slpy_wrapper

    echo ""
    ensure_env

    echo "docker" > "$WORK_DIR/.procode-mode"

    echo ""
    print_status "Configuring Claude Code model..."
    set_model_in_settings "$WORK_DIR/.claude/settings.local.json" "$use_bedrock"
    if [ "$use_bedrock" = "--bedrock" ]; then
        print_status "Configuring Claude Code authentication (Bedrock)..."
        WORK_DIR="$WORK_DIR" inject_aws_env_to_claude_settings "$WORK_DIR/.claude/settings.local.json" "local"
    fi

    echo ""
    print_status "Setup complete! (mode: docker)"
    echo ""
    echo "Next steps:"
    echo "  1. claude"
    echo "  2. Generate pipelines — just describe what you want:"
    echo "     Create a pipeline that reads from S3 and writes to Snowflake"
    if [ -z "$use_bedrock" ]; then
        echo ""
        echo "Claude Code auth: on first launch, log in with your Anthropic account (type /login if not prompted)."
        echo "  To use AWS Bedrock instead: ./install.sh docker --bedrock"
    fi
}

# --- Global install ---

cmd_global() {
    local subcmd=${1:-install}

    case "$subcmd" in
        remove) cmd_global_remove ;;
        *)      cmd_global_install "$@" ;;
    esac
}

cmd_global_install() {
    local use_bedrock=""
    for arg in "$@"; do [ "$arg" = "--bedrock" ] && use_bedrock="--bedrock"; done

    local skills=("snaplogic-slpy-gen" "snaplogic-deploy")

    mkdir -p "$HOME/.claude/skills"

    # --- slpy CLI wrapper ---
    install_slpy_wrapper

    # --- Skills ---
    for skill_name in "${skills[@]}"; do
        local skill_source="$WORK_DIR/.claude/skills/$skill_name"
        local skill_target="$HOME/.claude/skills/$skill_name"

        if [ ! -d "$skill_source" ]; then
            print_error "Skill not found at: $skill_source"
            exit 1
        fi

        if [ -L "$skill_target" ]; then
            print_warning "Skill '$skill_name' already installed. Updating symlink..."
            rm "$skill_target"
        elif [ -d "$skill_target" ]; then
            print_error "Directory exists at $skill_target (not a symlink)"
            echo "Remove it first: rm -rf $skill_target"
            exit 1
        fi

        ln -s "$skill_source" "$skill_target"
        print_status "Installed skill: $skill_name"
    done

    # --- MCP Servers ---
    if ! command -v claude &>/dev/null; then
        print_error "Claude Code not found. Install it first:"
        echo "  npm install -g @anthropic-ai/claude-code"
        exit 1
    fi

    register_mcp_server "pygen" "$WORK_DIR/scripts/mcp-pygen.sh"
    register_mcp_server "snaplogic-platform" "$WORK_DIR/scripts/mcp-platform.sh"

    # --- Global settings (effort level; model + Bedrock only if --bedrock) ---
    print_status "Configuring global Claude Code settings..."
    mkdir -p "$HOME/.claude"
    USE_BEDROCK="$use_bedrock" python3 - <<'PYTHON'
import json, os, sys

use_bedrock = os.environ.get("USE_BEDROCK", "") == "--bedrock"
settings_path = os.path.expanduser("~/.claude/settings.json")
backup_path = os.path.expanduser("~/.claude/procode-settings-backup.json")

settings = {}
if os.path.exists(settings_path):
    with open(settings_path) as f:
        try:
            settings = json.load(f)
        except json.JSONDecodeError:
            settings = {}

# Save previous values so global remove can restore them (absent keys saved as None)
backup = {
    "model": settings.get("model"),
    "effortLevel": settings.get("effortLevel"),
    "env.CLAUDE_CODE_USE_BEDROCK": settings.get("env", {}).get("CLAUDE_CODE_USE_BEDROCK"),
}
with open(backup_path, "w") as f:
    json.dump(backup, f, indent=2)

settings["effortLevel"] = "medium"
print("  effortLevel: medium")

if use_bedrock:
    if "env" not in settings:
        settings["env"] = {}
    settings["model"] = "us.anthropic.claude-sonnet-4-6[1m]"
    settings["env"]["CLAUDE_CODE_USE_BEDROCK"] = "1"
    print("  model: us.anthropic.claude-sonnet-4-6[1m]")
    print("  CLAUDE_CODE_USE_BEDROCK: 1")
else:
    # Default (Anthropic subscription/API): pin Sonnet 4.6 (1M context is the
    # default there) and remove any Bedrock flag previously set by procode.
    settings["model"] = "claude-sonnet-4-6"
    if "env" in settings:
        settings["env"].pop("CLAUDE_CODE_USE_BEDROCK", None)
        if not settings["env"]:
            del settings["env"]
    print("  model: claude-sonnet-4-6")
    print("  Claude auth: Anthropic subscription (default)")

with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2)
PYTHON

    if [ "$use_bedrock" = "--bedrock" ]; then
        print_status "Configuring Claude Code authentication (Bedrock)..."
        WORK_DIR="$WORK_DIR" inject_aws_env_to_claude_settings "$HOME/.claude/settings.json" "global"
    fi

    echo ""
    print_status "Global install complete!"
    echo ""
    echo "The skills and MCP servers are now available from any directory:"
    echo ""
    echo "  cd ~/projects/my-pipelines"
    echo "  claude"
    echo "  Create a pipeline that reads from S3..."
    echo "  Deploy and validate a pipeline on the platform"
    echo ""
    echo "Skills: snaplogic-slpy-gen, snaplogic-deploy"
    echo "MCP:    pygen, snaplogic-platform (user scope)"
    echo "CLI:    slpy → ~/.local/bin/slpy (Docker wrapper)"
    echo ""
    if [ -z "$use_bedrock" ]; then
        echo "Claude Code auth: on first launch, log in with your Anthropic account (type /login if not prompted)."
        echo "  To use AWS Bedrock instead: ./install.sh global --bedrock"
        echo ""
    fi
    echo "To remove: ./install.sh global remove"
}

cmd_global_remove() {
    local skills=("snaplogic-slpy-gen" "snaplogic-deploy")

    # --- Skills ---
    for skill_name in "${skills[@]}"; do
        local skill_target="$HOME/.claude/skills/$skill_name"
        if [ -L "$skill_target" ]; then
            rm "$skill_target"
            print_status "Removed skill: $skill_name"
        elif [ -d "$skill_target" ]; then
            print_error "$skill_target is a directory, not a symlink"
            echo "Remove manually if needed: rm -rf $skill_target"
        else
            print_warning "Skill '$skill_name' not installed"
        fi
    done

    # --- slpy CLI wrapper ---
    local slpy_target="$HOME/.local/bin/slpy"
    if [ -L "$slpy_target" ]; then
        rm "$slpy_target"
        print_status "Removed slpy CLI wrapper: $slpy_target"
    elif [ -e "$slpy_target" ]; then
        print_warning "$slpy_target is not a symlink — leaving it in place"
    fi

    # --- MCP Servers ---
    if command -v claude &>/dev/null; then
        claude mcp remove pygen -s user 2>/dev/null && \
            print_status "Removed MCP server: pygen" || \
            print_warning "MCP server 'pygen' not registered"
        claude mcp remove snaplogic-platform -s user 2>/dev/null && \
            print_status "Removed MCP server: snaplogic-platform" || \
            print_warning "MCP server 'snaplogic-platform' not registered"
    else
        print_warning "Claude Code not found, skipping MCP removal"
    fi

    # --- Global settings ---
    print_status "Restoring global Claude Code settings..."
    python3 - <<'PYTHON'
import json, os, sys

settings_path = os.path.expanduser("~/.claude/settings.json")
backup_path = os.path.expanduser("~/.claude/procode-settings-backup.json")

def prompt(msg):
    # Fall back to a safe default when no controlling terminal is available
    # (e.g. run non-interactively / in CI) instead of crashing on /dev/tty.
    try:
        with open("/dev/tty") as tty:
            sys.stdout.write(msg)
            sys.stdout.flush()
            return tty.readline().strip().lower()
    except OSError:
        print(msg + "[no TTY — defaulting to N]")
        return "n"

if not os.path.exists(settings_path):
    print("  ~/.claude/settings.json not found, nothing to restore")
    exit(0)

with open(settings_path) as f:
    try:
        settings = json.load(f)
    except json.JSONDecodeError:
        print("  Could not parse ~/.claude/settings.json, skipping")
        exit(0)

if os.path.exists(backup_path):
    with open(backup_path) as f:
        backup = json.load(f)

    # Restore non-AWS keys (model, effortLevel, CLAUDE_CODE_USE_BEDROCK) — no prompt needed
    for key in ("model", "effortLevel"):
        if backup.get(key) is None:
            settings.pop(key, None)
        else:
            settings[key] = backup[key]

    prev_bedrock = backup.get("env.CLAUDE_CODE_USE_BEDROCK")
    if prev_bedrock is None:
        if "env" in settings:
            settings["env"].pop("CLAUDE_CODE_USE_BEDROCK", None)
    else:
        settings.setdefault("env", {})["CLAUDE_CODE_USE_BEDROCK"] = prev_bedrock

    # Restore AWS keys — prompt once for all
    aws_keys = ["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_REGION"]
    aws_backup_keys = [k for k in aws_keys if f"env.{k}" in backup]

    if aws_backup_keys:
        answer = prompt(f"  Restore AWS credentials in {settings_path} to pre-install state? [y/N] ")
        if answer == "y":
            for key in aws_backup_keys:
                prev = backup[f"env.{key}"]
                if prev is None:
                    if "env" in settings:
                        settings["env"].pop(key, None)
                else:
                    settings.setdefault("env", {})[key] = prev
            print(f"  Restored: {', '.join(aws_backup_keys)}")
        else:
            print(f"  Skipped restoring: {', '.join(aws_backup_keys)}")

    # Clean up empty env block
    if "env" in settings and not settings["env"]:
        del settings["env"]

    os.remove(backup_path)
else:
    # No backup — remove the keys we know we set
    for key in ("model", "effortLevel"):
        settings.pop(key, None)
    if "env" in settings:
        for key in ("CLAUDE_CODE_USE_BEDROCK", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_REGION"):
            settings["env"].pop(key, None)
        if not settings["env"]:
            del settings["env"]
    print("  No backup found; removed procode-managed keys")

with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2)
PYTHON
}

# --- Utility commands ---

cmd_update() {
    local mode=$(cat "$WORK_DIR/.procode-mode" 2>/dev/null || echo "docker")

    echo "Current mode: $mode"
    echo ""

    case "$mode" in
        vscode)
            # Detect if running inside the dev container (no Docker socket available)
            if [ -f "/.dockerenv" ] && ! docker info &>/dev/null 2>&1; then
                echo "You are inside the dev container — image updates must be done from the host."
                echo ""
                echo "To update:"
                echo "  1. Open a terminal on your host machine (outside VS Code)"
                echo "  2. cd $(pwd)"
                echo "  3. ./install.sh update"
                echo "  4. Cmd+Shift+P → 'Dev Containers: Rebuild Container'"
                exit 0
            fi
            echo "This will:"
            echo "  - Pull latest Docker image from GHCR"
            echo "  - You will need to rebuild the dev container in VS Code afterward"
            echo ""
            read -p "Continue? [y/N] " confirm
            [ "$confirm" = "y" ] || [ "$confirm" = "Y" ] || { echo "Aborted."; exit 0; }
            echo ""

            print_status "Pulling latest image..."
            pull_image
            print_status "Updated to latest version"
            cmd_version
            echo ""
            echo "Next step: rebuild the container in VS Code"
            echo "  Cmd+Shift+P → 'Dev Containers: Rebuild Container'"
            ;;
        docker)
            echo "This will:"
            echo "  - Pull latest Docker image from GHCR"
            echo ""
            read -p "Continue? [y/N] " confirm
            [ "$confirm" = "y" ] || [ "$confirm" = "Y" ] || { echo "Aborted."; exit 0; }
            echo ""

            print_status "Pulling latest image..."
            pull_image
            print_status "Updated to latest version"
            cmd_version
            ;;
    esac
}

cmd_mode() {
    # Read-only: shows which setup was last run. Switch by re-running
    # ./install.sh vscode or ./install.sh docker (they write .procode-mode).
    local current=$(cat "$WORK_DIR/.procode-mode" 2>/dev/null || echo "docker")
    echo "Current mode: $current"
    echo ""
    echo "  vscode  Set up for the VS Code Dev Container"
    echo "  docker  Set up for CLI + Docker (default)"
    echo ""
    echo "To switch, re-run setup: ./install.sh vscode  or  ./install.sh docker"
}

cmd_version() {
    if docker image inspect "$FULL_IMAGE" &>/dev/null; then
        local version
        version=$(docker inspect --format='{{index .Config.Labels "org.opencontainers.image.version"}}' "$FULL_IMAGE" 2>/dev/null || echo "unknown")
        echo "sl-procode version ${version}"
    else
        print_warning "Image not found locally. Run './install.sh docker' first."
    fi
}

show_help() {
    echo "sl-procode — SnapLogic Pro Code Pipeline Generation Setup"
    echo ""
    echo "Usage: ./install.sh <command> [--bedrock]"
    echo ""
    echo "Setup commands:"
    echo "  vscode [--bedrock]  Setup for VS Code Dev Container"
    echo "  docker [--bedrock]  Setup for CLI + Docker"
    echo ""
    echo "  Default Claude Code auth: Anthropic subscription (browser login on first run)"
    echo "  --bedrock: use AWS Bedrock instead (requires AWS credentials in .env)"
    echo ""
    echo "Other commands:"
    echo "  global [--bedrock]  Install skill + MCP globally (use from any directory)"
    echo "  global remove       Remove global skill + MCP"
    echo "  update              Pull the latest Docker image"
    echo "  mode                Show current mode (vscode|docker)"
    echo "  version             Show installed version"
    echo "  help                Show this help"
    echo ""
    echo "Quick Start (VS Code — recommended):"
    echo "  1. ./install.sh vscode"
    echo "  2. Edit .env with your SnapLogic credentials"
    echo "  3. Open in VS Code → 'Reopen in Container'"
    echo ""
    echo "Quick Start (CLI + Docker):"
    echo "  1. cp .env.example .env && edit .env  (add your SnapLogic credentials)"
    echo "  2. ./install.sh docker"
    echo "  3. claude"
    echo ""
    echo "Then generate pipelines — just describe what you want:"
    echo "  Create a pipeline that reads from S3..."
}

# Main
case "${1:-help}" in
    vscode)   cmd_vscode "${@:2}" ;;
    docker)   cmd_docker "${@:2}" ;;
    global)   cmd_global "${@:2}" ;;
    update)   cmd_update ;;
    mode)     cmd_mode ;;
    version)  cmd_version ;;
    help|*)   show_help ;;
esac
