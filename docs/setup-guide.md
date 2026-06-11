# Setup Guide

Detailed reference for Pro Code setup, credentials, and authentication.

---

## Optional: Use from Any Directory (Environment 2 only)

By default, the skill and MCP servers are only available when you run `claude` from the `sl-procode` directory (project-level config). To make them available from any directory:

```bash
./install.sh global          # Symlinks skill + registers MCP servers globally
./install.sh global remove   # Undo global install
```

After global install, you can work from any directory:
```bash
cd ~/projects/my-pipelines
claude
/snaplogic-slpy-gen Create a pipeline...    # works here too
```

Not needed for Environment 1 (VS Code Dev Container) — you're always inside the container workspace.

---

## Commands

| Command | Description |
|---------|-------------|
| `./install.sh vscode` | Setup for VS Code Dev Container (Environment 1) |
| `./install.sh docker` | Setup for Terminal (Environment 2) |
| `./install.sh global` | Install skill + MCP globally (Environment 2 only) |
| `./install.sh global remove` | Remove global skill + MCP (Environment 2 only) |
| `./install.sh update` | Update — pulls latest Docker image |
| `./install.sh version` | Show installed version |
| `./install.sh help` | Show help |

---

## Credential Setup

The `.env` file is the recommended approach — it works reliably across both environments. Alternative options below have caveats for VS Code Dev Container (credentials only forward if VS Code is launched from a terminal).

**Option 1: Add to `~/.zshrc` (persistent across all terminals)**

Open `~/.zshrc` in a text editor and add these lines (replace with your actual values):

```bash
export AWS_ACCESS_KEY_ID="your-aws-key"
export AWS_SECRET_ACCESS_KEY="your-aws-secret"
export AWS_REGION="us-west-2"
export SNAPLOGIC_BASE_URL="https://your-instance.snaplogic.com"
export SNAPLOGIC_API_USER="your-email@company.com"
export SNAPLOGIC_API_PASS="your-password"
```

Then reload: `source ~/.zshrc`

Note: for VS Code Dev Container, you must launch VS Code from a terminal (`code .`) not from Finder/Spotlight, so the env vars are forwarded. If credentials are empty inside the container, check and export manually:
```bash
echo $AWS_ACCESS_KEY_ID    # if empty, export it:
export AWS_ACCESS_KEY_ID="your-aws-key"
export AWS_SECRET_ACCESS_KEY="your-aws-secret"
# ... etc
```

**Option 2: One-time export (per terminal session)**

```bash
export AWS_ACCESS_KEY_ID="your-aws-key"
export AWS_SECRET_ACCESS_KEY="your-aws-secret"
export AWS_REGION="us-west-2"
export SNAPLOGIC_BASE_URL="https://your-instance.snaplogic.com"
export SNAPLOGIC_API_USER="your-email@company.com"
export SNAPLOGIC_API_PASS="your-password"
```

Credentials are lost when the terminal closes. Useful as a quick fix inside a dev container or for testing.

---

## Claude Code Authentication

By default, Pro Code uses a standard **Anthropic subscription** for Claude Code. On first run, Claude Code prompts you to log in with your Anthropic account — no manual configuration needed. If it doesn't prompt (e.g. you've used Claude Code before), type `/login` to sign in.

### AWS Bedrock (Optional)

If your organization uses AWS Bedrock for Claude access, pass `--bedrock` to the install command:

```bash
./install.sh docker --bedrock
./install.sh global --bedrock
```

This automatically injects your AWS credentials from `.env` into Claude Code settings. Add the following to your `.env`:

```bash
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_REGION=us-west-2   # must be a US region
```

---

## Troubleshooting

### `/mcp` shows "No MCP servers configured"

1. Check if AWS credentials are set — Claude Code won't start MCP servers with missing env vars:
   ```bash
   echo $AWS_ACCESS_KEY_ID    # should print your key
   ```
   If empty, set up `.env` (see [README](../README.md)) and **open a new terminal** before running `claude`.

2. Run `/doctor` inside Claude Code — it shows MCP diagnostics including missing env vars.

3. If you see "New MCP server found" prompt, select "Use this and all future MCP servers in this project". If you dismissed it, reset and retry:
   ```bash
   claude mcp reset-project-choices
   claude
   ```

### `/mcp` shows `pygen` but tools fail

- `pygen_get_all_snap_names` doesn't need AWS credentials — if this fails, Docker may not be running.
- `pygen_query_snap_examples` needs AWS credentials (Bedrock embeddings) — check they're set.
- Check Docker is running: `docker ps`

### Skill not found (`/snaplogic-slpy-gen` doesn't appear)

Verify the skill exists in the project skills directory:
```bash
ls -la .claude/skills/snaplogic-slpy-gen/SKILL.md
```
Project skills under `.claude/skills/` are auto-discovered when you run `claude` from the repo root — no install step needed. If the file is missing, re-pull the repo (`git pull`).

### VS Code Dev Container: Credentials empty inside container

The dev container reads from `.env` file (via `runArgs: --env-file`). If credentials are empty:
- Make sure `.env` exists in the repo root: `cp .env.example .env`
- Rebuild the container after creating `.env`: `Cmd+Shift+P → "Dev Containers: Rebuild Container"`
- Or export directly inside the container terminal as a quick fix

### Docker image not found

```bash
./install.sh docker    # pulls from GHCR
```

### `Error response from daemon: denied` when pulling image

Your GitHub account can't access the container registry package. Ask a repo admin to grant you `read` access to the package:

> https://github.com/orgs/snap-developers/packages/container/sl-procode/settings

Once access is granted, re-run `./install.sh vscode` (or `./install.sh docker`).
