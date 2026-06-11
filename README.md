# sl-procode

SnapLogic Pro Code with Claude Code. Generate, validate, and deploy SnapLogic pipelines — all from Claude Code. Two MCP servers and slpy CLI tools provide snap discovery, pipeline examples, validation and pipeline execution, file management, platform operations. All dependencies, skills, and MCP connections are pre-configured.

Clone the repo, run one setup command, and start building pipelines — no need to install Python packages or configure MCP servers. The container image is pulled prebuilt from the registry.

---

## Installation

Pro Code supports two environments — pick one before you start:

| # | Environment | Experience | Best For |
|---|-------------|------------|----------|
| 1 | **VS Code Dev Container** | IDE — Chat with Claude in the VS Code sidebar UI; everything runs inside a pre-configured container | VS Code users who want a visual chat experience and zero-config setup |
| 2 | **Terminal** | CLI — Interact with Claude via terminal commands; only the MCP servers run in Docker | Terminal users or those who prefer their own editor |

Then follow Steps 1–4 below.

---

### Step 1: Prerequisites

**Required for both environments:**
- Docker: [Docker Desktop](https://www.docker.com/products/docker-desktop/) — install and **open the app** before running `./install.sh` (the Docker daemon only starts after first launch)

**Environment 1 only — VS Code Dev Container:**
- [VS Code](https://code.visualstudio.com/)

**Environment 2 only — Terminal:**
- [Claude Code CLI](https://docs.anthropic.com/en/docs/claude-code) — **version 2.1.157 or newer is required.**
  ```bash
  # Install or update to the latest
  npm install -g @anthropic-ai/claude-code

  # Check your version (must be >= 2.1.157)
  claude --version
  ```

### Step 2: Clone the Repo

```bash
# Clone via HTTPS
git clone https://github.com/Snap-Developers/sl-procode.git

# Or via SSH (if you have SSH keys configured)
git clone git@github.com:Snap-Developers/sl-procode.git

cd sl-procode  # Pro Code root directory
```

### Step 3: Set Up Credentials

```bash
cp .env.example .env
# Edit .env with your SnapLogic credentials
```

Fill in these values:

| Variable | What it is | Required |
|---|---|---|
| `SNAPLOGIC_BASE_URL` | Your SnapLogic instance URL (e.g. `https://elastic.snaplogic.com`) | Yes |
| `SNAPLOGIC_API_USER` | Your SnapLogic login email | Yes |
| `SNAPLOGIC_API_PASS` | Your SnapLogic password | Yes |
| `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_REGION` | AWS credentials for Bedrock | Only with `--bedrock` |

**Claude Code authentication:** By default, Claude Code uses your Anthropic subscription — on first run, log in when prompted (or type `/login` if it doesn't prompt). To use AWS Bedrock instead, pass `--bedrock` to the install command (e.g. `./install.sh docker --bedrock`). See [Claude Code Authentication](docs/setup-guide.md#claude-code-authentication) for details.

**Prefer setting env vars in your shell instead of `.env`?** See [Credential Setup](docs/setup-guide.md#credential-setup) for alternatives.

### Step 4: Set Up Your Environment

Make sure Docker Desktop is open before running setup, then follow the steps for your chosen environment:

#### Environment 1: VS Code Dev Container

```bash
# One-time setup (Docker login + pulls the prebuilt image)
./install.sh vscode
# Using AWS Bedrock for Claude instead of an Anthropic subscription? ./install.sh vscode --bedrock
```

Then open the repo in VS Code. If prompted to install the "Dev Containers" extension, install it, then click **"Reopen in Container"** (or `Cmd+Shift+P` → `Dev Containers: Reopen in Container`).

Open Claude Code in the sidebar and log in when prompted. If it doesn't prompt, type `/login` to sign in with your Anthropic account.

First time only: approve MCP servers when prompted. Then verify in the Claude Code sidebar:
- Type `/mcp` and press Enter — verify `pygen` and `snaplogic-platform` are connected
- Type `/` — look for `snaplogic-slpy-gen` and `snaplogic-deploy` in the autocomplete list

Once verified, just describe what you want in Claude Code:
```
Read ideas from Aha! tagged with Platform and write them to a CSV file
```

> Everything runs inside the container — Claude Code (as the VS Code extension), MCP servers, and slpy are all pre-installed. No `claude` CLI needed in the terminal.
> Generated files are saved into the repo folder on your host machine and persist when the container stops.

#### Environment 2: Terminal

```bash
# One-time setup (pulls Docker image)
./install.sh docker
# Using AWS Bedrock for Claude instead of an Anthropic subscription? ./install.sh docker --bedrock

# Start Claude Code
claude
```

First time only: approve MCP servers when prompted, then verify in Claude Code:
- Type `/mcp` and press Enter — verify `pygen` and `snaplogic-platform` are connected
- Type `/` — look for `snaplogic-slpy-gen` and `snaplogic-deploy` in the autocomplete list

Once verified, just describe what you want in Claude Code:
```
Read ideas from Aha! tagged with Platform and write them to a CSV file
```

#### Global Install (Optional, Environment 2 only) — Use Pro Code from Any Directory

> Applies to Terminal (Environment 2) only. The VS Code Dev Container is self-contained and does not need a global install.

By default, `claude` must be started from inside the `sl-procode` repo. The global install makes Pro Code available from **any directory** — so you can organize your pipeline projects however you like, keep them separate from the Pro Code repo, and start a Claude session directly in your working folder.

**How to install:**
```bash
cd sl-procode  # Pro Code root directory
./install.sh global
# Using AWS Bedrock for Claude instead of an Anthropic subscription? ./install.sh global --bedrock
```

**Example — work in your own project folder:**
```bash
mkdir ~/my-pipelines
cd ~/my-pipelines
claude
```

First time only: verify mcp are connected and skills are loaded in this project.

**To remove the global install:**
```bash
cd sl-procode  # Pro Code root directory
./install.sh global remove
```

---

## Keeping Pro Code Up to Date

Run the following whenever a new version is released:

```bash
git pull origin main
./install.sh update
```

`git pull` picks up skill, settings, and example updates from the repo. `./install.sh update` pulls the latest Docker image.

| Environment | After `./install.sh update` |
|---|---|
| **VS Code Dev Container** | Rebuild the container: `Cmd+Shift+P` → `Dev Containers: Rebuild Container` |
| **Terminal** | Restart Claude Code to pick up the new image |

> **Note:** `git pull` will never overwrite your pipeline files — only repo-owned files (skill, settings, examples) are updated.

---

## Getting Started

Describe what you want in plain English, and Pro Code discovers the right snaps, generates the pipeline, validates it, and can deploy it to your SnapLogic org — no snap names, connection types, or syntax needed.

For example:

```
Generate a pipeline that reads sales_data.csv, keeps only completed orders, computes revenue per order,
then groups by region and writes a per-region summary (total revenue, order
count, top categories) to sales_summary.json
```

> **For the full guided experience** — the two-prompt generate → deploy loop, worked examples, what happens under the hood, file management, and common gotchas — see the **[Cookbook](docs/cookbook.md)**.

---

## MCP Server Tools

Pro Code connects Claude Code to two MCP servers. These tools are available automatically — Claude uses them behind the scenes when you describe what you need.

### Platform MCP Server (`snaplogic-platform`)

| Tool | What It Does |
|---|---|
| `import_pipeline` | Upload a `.slp` file to the SnapLogic platform |
| `validate_pipeline` | Validate a pipeline on the platform without running it; returns per-snap errors |
| `execute_pipeline` | Trigger a pipeline run and return per-snap errors on failure |
| `upload_sldb` | Upload a file (data, expression library) to SLDB |
| `download_sldb_file` | Download a file from SLDB |
| `list_sldb_files` | Browse files and directories in SLDB |
| `delete_sldb_file` | Delete a file from SLDB |
| `move_sldb_file` | Move or rename a file within SLDB |
| `list_snaplexes` | List available Snaplexes and their runtime IDs |
| `get_snaplex_details` | Get details of a specific Snaplex |
| `refresh_organizations_and_assets_cache` | Fetch org hierarchy and crawl assets under a path |
| `save_user_preferences` | Save default org, project path, and Snaplex for the session |

### pygen MCP Server (`pygen`)

| Tool | What It Does |
|---|---|
| `pygen_query_snap_examples` | Search for snap usage examples by keyword (RAG) |
| `pygen_query_pipeline_examples` | Search for pipeline templates by description (RAG) |
| `pygen_get_all_snap_names` | List all 1200+ available snap names |
| `pygen_validate_snap_names` | Validate and correct snap names against the catalog |
| `pygen_get_snap_parameters` | Get parameters and options for specified snaps |
| `pygen_get_snap_documentation` | Get documentation for specified snaps |
| `pygen_get_snap_io_info` | Get input/output types, min/max counts, and snap pack info |
| `pygen_validate_connections` | Validate snap connection type compatibility in a pipeline |

---

## More Details

| Topic | Doc |
|---|---|
| End-to-end walkthrough, worked examples, workflow internals, gotchas | [docs/cookbook.md](docs/cookbook.md) |
| Commands, global install, credential options, Claude Code auth, troubleshooting | [docs/setup-guide.md](docs/setup-guide.md) |
