# Pro Code Cookbook

Pro Code is a conversational experience — describe what you want in plain English and Claude handles the technical work. You don't need to type any special commands to get started. Just talk to Claude.

---

## Contents

| Section | What it covers |
|---|---|
| [Hello World](#hello-world) | The two-prompt loop: generate, then deploy |
| [Example: Salesforce → Snowflake](#example-build-a-salesforce--snowflake-pipeline) | A full walkthrough plus "what if" branches (clarifying questions, editing, errors) |
| [More Scenarios](#more-scenarios) | Fix, refactor, generate from a file, build an expression library |
| [Under the Hood](#under-the-hood) | The full workflow diagram and a step-by-step breakdown of what Claude does |
| [Where Are My Files?](#where-are-my-files) | Where pipelines are stored and how to organize them |
| [Understanding the Mental Model](#understanding-the-mental-model) | How Pro Code maps to the SnapLogic Designer workflow |
| [Known Limitations & Gotchas](#known-limitations--gotchas) | What Pro Code can't do yet, and things to watch out for |

---

## Hello World

Two prompts take you from an idea to a pipeline running on the platform.

**1. Generate a pipeline:**

```
Build a pipeline that reads sales_data.csv from SLDB,
converts it to JSON, and writes the result back to SLDB
```

Claude generates `csv_to_json.py`, translates it to `csv_to_json.slp`, then runs `slpy exec csv_to_json.py` to execute the pipeline locally against real data and verify the pipeline it generated actually works — all automatically.

**2. Deploy it:**

```
Deploy it to the snaplogic org, projects/Mark/hello-world path
```

Claude uploads the pipeline to your SnapLogic org and validates it on the platform. Done — it's live.

That's the whole loop. The examples below show more scenarios; later sections explain what happens behind those two prompts and how to handle the variations you'll hit in real work.

---

## Example: Build a Salesforce → Snowflake Pipeline

### Happy Path

```
You:    Build a pipeline that reads customer orders from Salesforce,
        filters cancelled ones, and writes to Snowflake

Claude: Generates salesforce_to_snowflake.py and .slp

You:    Deploy it to SLDemo org, projects/Mark/Salesforce

Claude: Deploys and validates. Pipeline is live.

You:    Run it

Claude: Triggers the run. Returns status and record count.
```

### What if Claude asks a clarifying question?

```
Claude: Which Salesforce object — Order, Opportunity, or a custom object?

You:    Order object, filter where Status = 'Cancelled'

Claude: Got it — continuing...
```
Just answer and Claude continues. Preempt this by being specific upfront.

### What if you want to tweak the .py directly?

Open the generated `.py` in any editor. Change a parameter — a field name, a filter value, a URL — save it, then:

```
You:    Deploy it

Claude: Re-translates your edited .py and deploys it.
```

### What if validation fails?

```
Claude: Validation failed — Mapper snap: Missing property value on $.subtotal

You:    Fix it — subtotal should be qty × unit_price

Claude: Fixes .py, retranslates, redeploys, validates again. Passed.
```

### What if you want to understand the error first?

```
Claude: Execution failed — NullPointerException on $.items

You:    Why would items be null?

Claude: Salesforce Orders return line items as a nested child object.
        We need a child read snap first. Want me to update the pipeline?

You:    Yes, and also add a log snap to trace the data shape

Claude: Updates .py, redeploys, validates, executes.
```

---

## More Scenarios

### Fix a failing pipeline
```
You:    Validate pipeline.slp
Claude: Validates on the platform; reports "Mapper snap: invalid
        expression on $.subtotal"
You:    Fix the Mapper expression
Claude: Edits pipeline.py, re-translates to pipeline.slp, redeploys,
        and re-validates — now passes
```

### Refactor an existing pipeline
```
You:    Add error handling to pipeline.py —
        bad records should go to errors.jsonl in SLDB
Claude: Adds an error view + BinaryFileWriter to pipeline.py,
        re-translates to pipeline.slp
You:    Deploy it
Claude: Uploads pipeline.slp via import_pipeline and validates it
```

### Generate from a local file
```
You:    Upload sales_data.csv to SLDB at /snaplogic/my-project/
Claude: Uploads sales_data.csv to SLDB via upload_sldb

You:    Read sales_data.csv from SLDB, calculate subtotal per order
        (qty × unit_price), write JSON summary to SLDB
Claude: Generates pipeline.py, translates to pipeline.slp, and runs
        it locally to verify

You:    Deploy it
Claude: Uploads pipeline.slp via import_pipeline and validates it
```

### Build a reusable expression library
```
You:    Create a date helpers expression library —
        today's date, previous month start/end, ISO formatting
Claude: Generates date_helpers.expr

You:    Upload date_helpers.expr to SLDB at /snaplogic/my-project/
Claude: Uploads date_helpers.expr to SLDB via upload_sldb

You:    Create a pipeline that reads orders and adds date fields
        using date_helpers.expr
Claude: Generates pipeline.py referencing the library, translates,
        and runs it locally to verify

You:    Deploy it
Claude: Uploads pipeline.slp via import_pipeline and validates it
```

---

## Under the Hood

Behind those prompts, Claude runs a sequence of steps for you — discovering snaps, writing code, translating, testing locally, uploading, and validating. Here's the full workflow:

**The big picture:** The generated `pipeline.py` is the source of truth: every error loops back to editing the `.py`, then re-running from there.

The steps below explain each box. Claude runs all of these for you, but some of them are also commands you can run yourself.

### 1. Discover snaps (pygen MCP)

Claude figures out which snaps your pipeline needs and how to configure them, using the **pygen MCP server**:
- Searches for relevant snaps and pipeline examples by keyword (RAG)
- Validates snap names against the 1200+ snap catalog
- Pulls parameter schemas, documentation, and input/output types
- Checks that connections between snaps are type-compatible

This is why you don't need to know snap names or parameters — Claude looks them up.

### 2. Generate `pipeline.py` (SLPy source)

Claude writes the pipeline as **SLPy** — a readable, Python-like source format. This `.py` file is your source of truth: you can read it, edit it directly, or ask Claude to change it.

### 3. Translate (`pipeline.py` → `pipeline.slp`)

The platform doesn't run Python directly — it needs its native JSON format (`.slp`). Translation converts your `.py` into a platform-compatible `.slp`, and `-strict` validates snap names, parameters, and connections along the way. **Required for every deploy.** Claude runs it automatically, but you can run it yourself after editing the `.py`:

```bash
slpy translate -src pipeline.py -dest pipeline.slp -strict
slpy translate -src pipeline.py -dest pipeline.slp -strict -expr   # also validate expression syntax
slpy validate-expression -expr-lib date_helpers.expr               # validate an expression library
```

**Success:** no output, `.slp` file created. **Error:** line number and message — e.g. `Error: Line 42: Invalid snap name`. On error, Claude loops back to step 2 to fix the `.py`.

### 4. Local execution (`slpy exec`)

Claude runs the pipeline on your machine against real data — catching transformation errors (null references, bad expressions, wrong field names) before anything reaches the platform.

```bash
slpy exec pipeline.py                    # basic run
slpy exec pipeline.py --verbose          # detailed output per snap
slpy exec pipeline.py -e param=value     # pass pipeline parameters
slpy exec pipeline.py --dry-run          # show structure without running
```

**Supported snaps for local execution:**

| Category | Snaps |
|---|---|
| File I/O | `BinaryFileReader`, `BinaryFileWriter` |
| Parsing | `TransformCSVParser`, `TransformJSONParser`, `TransformXMLParser`, `TransformExcelParser`, `TransformParquetParser`, `TransformFixedWidthParser` |
| Formatting | `TransformCSVFormatter`, `TransformJSONFormatter`, `TransformXMLFormatter`, `TransformExcelFormatter`, `TransformParquetFormatter`, `TransformFixedWidthFormatter` |
| Transform | `TransformMapper`, `TransformAggregate`, `TransformSort`, `TransformJoin`, `TransformGroupByFields`, `TransformPivot`, `TransformStructure`, `TransformUnique`, `TransformSequence`, `TransformDiff`, `TransformConditional`, `TransformConstant`, `TransformInMemoryLookup` |
| Flow | `FlowCopy`, `FlowRouter`, `FlowUnion`, `FlowFilter`, `FlowHead`, `FlowTail`, `FlowGate`, `FlowExit`, `FlowPipelineExecute`, `FlowHTTPRouter`, `FlowBinaryCopy`, `FlowBinaryRouter`, `FlowDataValidator` |
| Generators | `TransformCSVGenerator`, `TransformJSONGenerator`, `TransformXMLGenerator` |
| Other | `Script`, `APISuiteHTTPClient`, `TransformEncryptField`, `TransformDecryptField` |

**Snaps that cannot run locally** (require platform connectivity): Salesforce, Snowflake, NetSuite, SAP, database connectors, and most enterprise integration snaps. For these, Claude automatically generates a **test segment** — a copy of the pipeline that replaces the non-local snaps with file readers/writers, keeping all transformation logic identical — so the transformation logic can still be validated locally before deploying.

### 5. Upload (`import_pipeline` + `upload_sldb` MCP tools)

When you say "deploy it", Claude uploads the `.slp` to your SnapLogic org at the path you specify using the `import_pipeline` tool. If the pipeline already exists at that path, it's overwritten.

Claude also uploads any supporting files the pipeline depends on using the `upload_sldb` tool — for example, expression libraries (`.expr`) or input data files referenced by the pipeline. This ensures the pipeline has everything it needs once it's on the platform.

**Specifying org and project path.** The first time you deploy in a session, Claude asks for:
- **Org** — your SnapLogic organization name (e.g. `snaplogic`, `SLDemo`)
- **Project path** — where to store the pipeline (e.g. `projects/my-name/my-project`)
- **Snaplex** — which runtime to use for validation

Claude saves these for the rest of the session so you don't repeat them. You can also include them upfront:

```
You:    Deploy s3_to_snowflake.slp to SLDemo org, projects/Mark/Salesforce path
```

**Parent/child pipelines.** List child pipelines before the parent so the parent can reference them during validation. Claude calls `import_pipeline` once per file automatically:

```
You:    Deploy child_pipeline.slp, then parent_pipeline.slp to SLDemo org,
        projects/Mark/Salesforce path
```

**Connection accounts are not deployed.** Claude imports the `.slp` and may reference account names in the pipeline (e.g. `Gmail SMTP account`), but it cannot create or configure the actual account credentials — those must be set up manually in SnapLogic Designer after deployment. See [Known Limitations](#known-limitations--gotchas).

### 6. Validate (`validate_pipeline` MCP tool)

After upload, Claude validates the pipeline on the platform — the real equivalent of Designer's **Validate** button. This catches platform-side issues that local checks can't (e.g. missing account references). On error, Claude loops back to step 2 to fix the `.py` and redeploy.

> **Local checks vs. platform validation:** Steps 3–4 (`slpy translate -strict`, `slpy exec`) run *locally* — fast and cheap, before anything touches the platform. Step 6 (`validate_pipeline`) runs *on the platform*. Pro Code does the local checks first to catch errors early, then platform validation on deploy.

> **⚠️ Report non-conformance:** Local execution and platform behavior should agree. If you hit a case where **local `slpy exec` passes but platform validation/execution fails**, or **local fails but the platform succeeds**, that's a non-conformance between the local engine (PCC) and the SnapLogic platform — please report it to the Pro Code team.

### 7. Execute (`execute_pipeline` MCP tool)

When you say "run it", Claude triggers the pipeline on the platform and returns the run status — including per-snap errors if it fails.

---

## Where Are My Files?

Pro Code works with three file types, all stored locally:

| Extension | What it is |
|---|---|
| `.py` | SLPy pipeline source — declarative Python-like syntax, your source of truth |
| `.slp` | Translated pipeline — SnapLogic JSON format, the deployable artifact |
| `.expr` | Expression library — reusable functions shared across pipelines |

By default, you run `claude` from inside the **`sl-procode`** repo folder, so all generated files land there — locally on your machine. Files persist across sessions; they're just files on disk.

```
You:    Build a pipeline that reads from S3 and writes to Snowflake

Claude: Creates s3_to_snowflake.py and s3_to_snowflake.slp
        in the sl-procode folder
```

**To keep things organized, you have three options:**

1. **Use a subfolder inside the repo** — tell Claude where to put files at the start of a session:
   ```
   You:  Put all generated files in my-pipelines/salesforce-project/
   ```
   This keeps your work separate from the repo's own files while still running Claude from `sl-procode`.

2. **Run Claude from any folder (global install)** — a one-time setup that makes Pro Code available everywhere, so you can keep pipelines outside the repo entirely:
   ```bash
   ./install.sh global    # one-time setup
   ```
   ```bash
   cd ~/my-pipelines && claude    # now works from any directory
   ```

3. **Just use the repo root** — fine for quick experiments; files accumulate in `sl-procode`.

---

## Understanding the Mental Model

Pro Code is a **developer experience** — pipelines are code, not visual diagrams. The two tools build a pipeline through fundamentally different mechanisms:

**SnapLogic Designer (visual):**
```
Drag snaps onto canvas → configure each snap's params → validate on platform → save into a project space
```

**Pro Code (conversational / code):**
```
Describe in plain English → Claude generates .py → translates to .slp → imports to the platform
```

The key difference is the **`.py` → `.slp` translation step**, which has no Designer equivalent. In Designer the pipeline is always the platform's native `.slp` format under the hood. In Pro Code you work in `.py` (a readable, editable source format), and Claude translates it to `.slp` (the deployable artifact) for you automatically.

### Action-by-action

The order below reflects the natural workflow. Note that **translation and local execution happen on your machine first**, then **deploy → platform validate → platform execute** happen on the platform.

| Step | SnapLogic Designer | Pro Code |
|---|---|---|
| **Build** the pipeline | Drag snaps onto the canvas | Describe it in plain English |
| **Set snap parameters** | Configure each snap in the UI | Claude looks up the correct params via the pygen MCP server (snap docs, parameter schemas, connection rules), sets them, and you review/edit the `.py` |
| **Edit a snap** | Click the snap, change a field | Edit the `.py` directly, or ask Claude |
| **Translate** (local) | — (always native `.slp`) | Claude runs `slpy translate -strict` automatically — `.py` → platform-compatible `.slp` |
| **Test locally** | — (no local execution) | Claude runs `slpy exec` against real data for supported snaps |
| **Deploy** into a project space | Save / check in | Ask Claude: "Deploy it to {org}, {project path}" |
| **Validate** on the platform | Click **Validate** | Claude calls the `validate_pipeline` tool on deploy |
| **Execute** on the platform | Click **Execute** (on a Snaplex) | Ask Claude: "Run it" |
| **Understand** the pipeline | Read the canvas visually | Ask Claude: "Explain what this pipeline does" |

> **Two local-only steps with no Designer equivalent:** *Translation* (`.py` → `.slp`) is required because Claude writes Python but the platform needs native `.slp` — Claude does it automatically. *Local execution* (`slpy exec`) lets you test transformation logic on your machine before deploying, for snaps that support it.
>
> **Validate vs. translate:** `slpy translate -strict` is a *local* check (snap names, params, connections, expression syntax). `validate_pipeline` is the *platform-side* validation — the real equivalent of Designer's Validate button. Pro Code runs the local check first to catch errors cheaply, then platform validation on deploy.

---

## Known Limitations & Gotchas

| Topic | Detail |
|---|---|
| **Connection accounts** | Pro Code cannot create or configure connection accounts (Salesforce, Snowflake, SMTP, etc.) — these must be set up manually in SnapLogic Designer. |
| **Pipeline promotion** | No built-in support for promoting pipelines between orgs (dev → staging → prod). Each deploy targets one org/path. Promotion requires manually deploying to each environment. |
| **Download from platform** | Cannot yet download an existing platform pipeline directly. Pro Code only manages pipelines it has generated locally. As a workaround, manually export the `.slp` from SnapLogic Designer, then ask Claude to translate it to `.py` and refine it from there. (A built-in `export_pipeline` tool is planned for a future release.) |
| **Execution history** | Cannot view past execution logs or history — only the run Claude just triggered. |
| **Session state** | Org, path, and snaplex preferences are saved per session only — a new `claude` session starts fresh. |
| **Local files only** | Pro Code works with files in your current directory. Keep pipeline files in your working folder. |