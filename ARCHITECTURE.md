# ARCHITECTURE.md

Comprehensive architectural design document for rummy.nvim.

## Overview

rummy.nvim is a thin Neovim client for the Rummy agent service. All AI logic lives server-side. The plugin handles: user input capture, RPC transport, UI rendering, and local state (context).

### Configuration

```lua
require("rummy").setup({
  host = "127.0.0.1",       -- Rummy server host (default: "127.0.0.1")
  port = 3044,               -- Rummy server port (default: 3044)
  log_path = "/tmp/rummy_client.log",           -- Client log file (default)
  background_log_path = "/tmp/rummy_background.log",  -- Background process log (default)
  persona_dir = "~/.rummy/personas",            -- Persona markdown files (default)
  skill_dir = "~/.rummy/skills",              -- Skill markdown files (default)
})
```

All config values are optional. Omitted keys use defaults. The background process receives `host`, `port`, and `background_log_path` via environment variables (`RUMMY_HOST`, `RUMMY_PORT`, `RUMMY_LOG_PATH`) since it runs as an isolated headless nvim instance.

### Module Map

| Module | Role |
|---|---|
| `init.lua` | Entry point. Passes opts to `config.setup()`, then calls `commands.setup()`, `ui.setup()`, `statusline.setup_highlights()`. |
| `config.lua` | Centralized configuration with defaults. All modules read from `config.get(key)`. |
| `client.lua` | RPC client. Spawns background process, sends JSON-RPC 2.0, dispatches responses. |
| `background_client.lua` | Isolated headless nvim process. WebSocket bridge to Rummy server. Reads host/port/log from env vars. |
| `commands.lua` | All `:Rummy*` and `:AI` command registration. Thin wrappers over `client.send()`. |
| `ui.lua` | Floating window modal. Markdown rendering with atomic turn replacement and folding. |
| `selection.lua` | Visual selection capture. Outputs `<selection>` XML envelope. |
| `keymaps.lua` | Polite default keybindings. Only applied on explicit `apply_default_keymaps()`. |
| `diff.lua` | Finding resolution engine. Receives `editor/diff` notifications, presents vim diff splits, applies udiff patches, sends `run/resolve`. Supports yolo (auto-accept) mode. |
| `patch.lua` | Unified diff parser and applicator. Parses `@@ -a,b +c,d @@` hunks, applies to file content. |
| `statusline.lua` | Statusline provider. Returns formatted string with run alias, tokens, cost, status, yolo. |

### Logging

| Log file | Source | Content |
|---|---|---|
| `/tmp/rummy_client.log` | `client.lua` | All SEND/RECV JSON-RPC, dispatch decisions, errors |
| `/tmp/rummy_background.log` | `background_client.lua` | WebSocket connect/handshake, frame send/recv, stdin forwarding |

`demo.sh` wipes both logs on start for clean runs.

---

## Commands

### Registered Commands (source of truth: `commands.lua`)

| Command | nargs | Accepts range | Accepts bang | Description |
|---|---|---|---|---|
| **Interaction** |
| `RummyToggle` | 0 | — | — | Open/close history modal |
| `RummyAsk` | `*` | yes | yes (noContext) | Ask mode — inquiry |
| `RummyAct` | `*` | yes | yes (noContext) | Act mode — surgical edits |
| `RummyRun` | `*` | yes | — | Run mode — execute command, capture output, send to server |
| `RummyAskNew` | `*` | yes | — | Ask with `reset=true` (new session) |
| `RummyActNew` | `*` | yes | — | Act with `reset=true` |
| `RummyAskDumb` | `*` | yes | — | Ask with `noContext=true` |
| `RummyActDumb` | `*` | yes | — | Act with `noContext=true` |
| `RummyFork` | `*` | yes | — | Act with `fork=true` |
| `RummyAskFork` | `*` | yes | — | Ask with `fork=true` |
| `RummyActFork` | `*` | yes | — | Act with `fork=true` |
| **Session** |
| `RummyClear` | 0 | — | — | Reset session. Sends `clear` RPC. |
| `RummyStop` | 0 | — | — | Interrupt current generation |
| `RummyModel` | `?` | — | — | Select model. With args: direct selection. Without args: picker. Stores selection; next ask/act starts a new run with that model. |
| `RummyPersona` | 0 | — | — | Pick persona from `~/.rummy/personas/*.md` |
| **Run Management** |
| `RummyRuns` | 0 | — | — | Sends `getRuns` RPC, shows server-provided list of runs |
| `RummyRename` | 1 | — | — | Rename current run. Single arg: new name (`[a-z_]{1,20}`). Sends `run/rename` RPC. |
| **Diff Management** |
| `RummyAccept` | 0 | — | — | Accept pending diff |
| `RummyReject` | 0 | — | — | Reject pending diff |
| `RummyNext` | 0 | — | — | Jump to next diff |
| `RummyPrev` | 0 | — | — | Jump to previous diff |
| **Context** |
| `RummyActive` | `?` file | — | — | Set file/pattern to active visibility |
| `RummyReadOnly` | `?` file | — | — | Set file/pattern to read-only visibility |
| `RummyIgnore` | `?` file | — | — | Set file/pattern to ignored |
| `RummyDrop` | `?` file | — | — | Demote file/pattern to mappable |
| `RummyFiles` | 0 | — | — | Request full project file tree from server |
| `RummyStatus` | `?` file | — | — | Request visibility status of a file |
| **Test** |
| `RummyTest` | `?` | — | — | With args: set test command. Without args: run saved command, prompt before sending results. |
| `RummyTestAuto` | 0 | — | — | Run saved test command and auto-send results to model without prompting. |
| **Skills** |
| `RummySkill` | `?` | — | — | Toggle skills. With `+name`/`-name`: direct add/remove. Without args: picker. |
| **Mode** |
| `RummyYolo` | 0 | — | — | Toggle yolo (auto-accept) mode for diffs and commands. |
| **Meta** |
| `RummyInit` | 0 | — | — | Initialize project connection |
| `RummyPing` | 0 | — | — | Ping the server |
| `RummyStop` | 0 | — | — | Abort pending diffs and stop the background process. |
| `RummyDiscover` | 0 | — | — | Request server capabilities, log to configured log path. |

---

## Keymaps

### Registered Keymaps (source of truth: `keymaps.lua`)

All keymaps are polite — only applied via `require("rummy").apply_default_keymaps()`.

| Mode | Keybinding | Maps to | Description |
|---|---|---|---|
| **Interaction** |
| n | `<leader>aa` | `:AI<CR>` | Toggle Modal |
| n | `<leader>a?` | `:AI? ` | Ask Mode |
| n | `<leader>a:` | `:AI: ` | Act Mode |
| n | `<leader>a!` | `:AI! ` | Run Mode |
| v | `<leader>a?` | `:AI? ` | Ask with selection |
| v | `<leader>a:` | `:AI: ` | Act with selection |
| v | `<leader>a!` | `:AI! ` | Run with selection |
| **Modifiers** |
| n | `<leader>af` | `:AI???? ` | Fork run |
| n | `<leader>aN` | `:AI?? ` | New session |
| n | `<leader>ad` | `:AI??? ` | Dumb/no context |
| n | `<leader>ab` | `:AI... ` | BTW inject |
| **Session** |
| n | `<leader>aX` | `:AI/clear<CR>` | Clear Session |
| n | `<leader>ax` | `:AI/stop<CR>` | Stop Generation |
| n | `<leader>ap` | `:RummyPersona<CR>` | Select Persona |
| n | `<leader>am` | `:RummyModel<CR>` | Select Model |
| **Run Management** |
| n | `<leader>ar` | `:RummyRuns<CR>` | Switch Run |
| n | `<leader>aR` | `:RummyRename <run>` | Rename Run |
| n | `<leader>as` | `:RummySkill<CR>` | Toggle Skills |
| n | `<leader>aY` | `:RummyYolo<CR>` | Toggle Yolo |
| **Temperature** |
| n | `<leader>a<Up>` | `:RummyTempUp<CR>` | Temperature Up |
| n | `<leader>a<Down>` | `:RummyTempDown<CR>` | Temperature Down |
| **Context** |
| n | `<leader>aA` | `:RummyActive<CR>` | Set Active |
| n | `<leader>aI` | `:RummyIgnore<CR>` | Set Ignored |
| n | `<leader>aO` | `:RummyReadOnly<CR>` | Set ReadOnly |
| n | `<leader>aD` | `:RummyDrop<CR>` | Drop from Context |
| **Diff** |
| n | `<leader>ay` | `:RummyAccept<CR>` | Accept Proposal |
| n | `<leader>ae` | `:RummyAcceptEdits<CR>` | Accept My Edits |
| n | `<leader>an` | `:RummyReject<CR>` | Reject Change |
| n | `<leader>a]` | `:RummyNext<CR>` | Next Diff |
| n | `<leader>a[` | `:RummyPrev<CR>` | Prev Diff |
| **Info** |
| n | `<leader>aF` | `:RummyFiles<CR>` | List Files |
| n | `<leader>aS` | `:RummyStatus<CR>` | File Status |
| **Test** |
| n | `<leader>at` | `:RummyTest ` | Set/Run Test |
| n | `<leader>aT` | `:RummyTestAuto<CR>` | Auto-Send Test Results |

---

## AI Metacommand

The `:AI` command is a multiplexer registered in `commands.lua`.

### Prefix Shorthands

| Syntax | Meaning | Modifier count |
|---|---|---|
| `:AI` (no args) | Toggle modal | — |
| `:AI [prompt]` | Ask mode (default) | — |
| `:AI? [p]` | Ask | 1 = standard |
| `:AI?? [p]` | Ask + reset | 2 = new session |
| `:AI??? [p]` | Ask + noContext | 3 = no context |
| `:AI???? [p]` | Ask + fork | 4+ = fork run |
| `:AI: [p]` | Act | Same modifier pattern |
| `:AI:: [p]` through `:AI:::: [p]` | Act + modifiers | Same |
| `:AI! [c]` | Run | Same modifier pattern |
| `:AI!! [c]` through `:AI!!!! [c]` | Run + modifiers | Same |
| `:AI/[sub] [args]` | Subcommand router | See table below |

### Command Abbreviations (cabbrev)

Vim can't natively parse `:AI?` as a command. These abbreviations intercept the cmdline and insert a space: `AI?` → `AI ?`.

| cabbrev | Expands to |
|---|---|
| `AI?` through `AI????` | `AI ?` through `AI ????` |
| `AI:` through `AI::::` | `AI :` through `AI ::::` |
| `AI!` through `AI!!!!` | `AI !` through `AI !!!!` |
| `AI/` | `AI /` |

The abbreviation function uses exact match (`==#`) to only trigger when the cmdline is exactly the abbreviation text.

### AI/ Subcommand Routing

Explicit mapping in `commands.lua`. Unmatched subcommands fall through to `Rummy` + capitalize(sub).

| Subcommand | Routes to |
|---|---|
| `AI/init` | `RummyInit` |
| `AI/ping` | `RummyPing` |
| `AI/model` | `RummyModel` |
| `AI/files` | `RummyFiles` |
| `AI/active` | `RummyActive` |
| `AI/readOnly` | `RummyReadOnly` |
| `AI/ignore` | `RummyIgnore` |
| `AI/drop` | `RummyDrop` |
| `AI/test` | `RummyTest` |
| `AI/testAuto` | `RummyTestAuto` |
| `AI/status` | `RummyStatus` |
| `AI/persona` | `RummyPersona` |
| `AI/runs` | `RummyRuns` |
| `AI/rename` | `RummyRename` |
| `AI/clear` | `RummyClear` |
| `AI/stop` | `RummyStop` |
| `AI/accept` | `RummyAccept` |
| `AI/reject` | `RummyReject` |
| `AI/next` | `RummyNext` |
| `AI/prev` | `RummyPrev` |
| `AI/skill` | `RummySkill` |
| `AI/yolo` | `RummyYolo` |
| `AI/abort` | `RummyStop` |
| `AI/discover` | `RummyDiscover` |

---

## RPC Protocol

### Transport

Client (client.lua) → JSON-RPC over stdin/stdout → Background process (background_client.lua) → WebSocket (RFC 6455) → Rummy server (default port 3044, configurable).

### Data Normalization

All server payloads are normalized at the JSON decode boundary in `client.lua` before any handler touches them:
- `vim.NIL` (JSON null) → `nil` (recursively, all nested fields)
- `\r` stripped from all strings (handles `\r\n` line endings)
- Applied once via `normalize()` in `on_stdout`

Handlers and UI code never need to check for `vim.NIL` or strip `\r`. The `ui.lua` guards for `vim.NIL` are retained as defense-in-depth for direct callers that bypass the dispatch chain.

### Error Isolation

All dispatch handlers are wrapped in `pcall`. A crash in one notification handler never prevents other notifications from being processed. Errors are logged to the client log file.

### JSON-RPC 2.0 Messages

**Requests** (client → server, has `id`):
```json
{ "jsonrpc": "2.0", "method": "...", "params": { ... }, "id": "method-YYYYMMDDHHMMSS-XXXX" }
```

**Notifications** (client → server, no `id`):
```json
{ "jsonrpc": "2.0", "method": "...", "params": { ... } }
```

**Responses** (server → client):
```json
{ "jsonrpc": "2.0", "id": "...", "result": { ... } }
```

### Client → Server Methods (from `discover`)

| Method | Params | Sent by | Status |
|---|---|---|---|
| `ping` | — | `RummyPing` | ✓ |
| `init` | `projectPath`, `projectName`, `clientId`, `projectBufferFiles`, `temperature?` | `RummyInit` / auto | ✓ |
| `discover` | — | `RummyDiscover` | ✓ |
| `getModels` | — | `RummyModel` (when cache empty) | ✓ |
| `getFiles` | — | `RummyFiles` | ✓ |
| `fileStatus` | `path` | `RummyStatus` | ✓ |
| `activate` | `pattern` (glob) | `RummyActive` | ✓ |
| `readOnly` | `pattern` (glob) | `RummyReadOnly` | ✓ |
| `ignore` | `pattern` (glob) | `RummyIgnore` | ✓ |
| `drop` | `pattern` (glob) | `RummyDrop` | ✓ |
| `ask` | `prompt`, `model?`, `run?` | `RummyAsk` and variants | ✓ |
| `act` | same as ask | `RummyAct`, `RummyRun`, `RummyTest`, `RummyTestAuto` | ✓ |
| `getRuns` | — | `RummyRuns` | ✓ |
| `run/rename` | `run`, `name` | `RummyRename` | ✓ |
| `run/resolve` | `run`, `resolution: { category, id, action }` | `RummyAccept` / `RummyReject` | ✓ |
| `run/abort` | `run` | `diff.abort()` | ✓ |
| `run/inject` | `run`, `message` | `:AI... message` (BTW syntax) | ✓ |
| `setTemperature` | `temperature` | `RummyTempUp` / `RummyTempDown` | ✓ |
| `getTemperature` | — | — | ✓ |
| `getSkills` | — | `RummySkill` (picker) | ✓ |
| `persona` | `text` | `RummyPersona` | ✓ |
| `skill/add` | `name` | `RummySkill` | ✓ |
| `skill/remove` | `name` | `RummySkill` | ✓ |

`clear` and `stop` are client-side only — no RPC sent. `RummyClear` resets the modal. `RummyStop` kills the background process.

### Server → Client Notifications (from `discover`)

| Method | Description | Handler | Status |
|---|---|---|---|
| `run/step/completed` | Turn finished. Structured turn object. | Updates run, renders turn | ✓ |
| `run/progress` | `run`, `turn`/`sequence`, `status` (`thinking`/`processing`/`retrying`). Three per turn: before LLM call, after response, on protocol retry. | Echoes to cmdline with turn sequence. `retrying` uses `WarningMsg` highlight. | ✓ |
| `ui/render` | Streaming output fragments. | Renders in history modal | ✓ |
| `ui/notify` | Toast notifications (text + level). | `vim.notify` | ✓ |
| `editor/diff` | `findingId`, `type`, `file`, `patch` (udiff), `run`. One per proposed edit, arrives during turn. | Queues finding, opens vim diff split (or auto-applies in yolo mode) | ✓ |
| `ui/prompt` | `findingId`, `question`, `options` (`[{ label, description }]`), `run`. Model asks user a question. | Presents `vim.ui.select` with labels + "Other". Resolves via `run/resolve` with `category: "notification"`, `id: findingId`, `action: "responded"`, `answer: choice`. | ✓ |
| `run/env` | `run`, `findingId`, `command`. Model wants to gather info. | Prompts user for confirmation (auto-executes in yolo mode). Resolves with `output` and `isError`, or `action: "rejected"` on deny. | ✓ |
| `run/run` | `run`, `findingId`, `command`. Model wants to execute a command. | Same behavior as `run/env`. The semantic distinction (read-only vs side-effecting) is for the model's benefit. | ✓ |

### Turn Object Schema (from live capture)

Top-level fields: `sequence`, `system`, `user`, `context`, `errors`, `warnings`, `infos`, `files`, `assistant`, `usage`, `model`

Assistant fields: `content`, `reasoning_content`, `todo`, `next_todo`, `known`, `unknown`, `summary`

Todo item schema: `{ tool, argument, description, completed }` (e.g. `{ tool: "read", argument: "AGENTS.md", description: "review project status", completed: false }`)

### Response Dispatch (by original request method)

| Original method | Response handling |
|---|---|
| `INIT` | Marks client as initialized. No model data extracted — model display is set by `run/step/completed` and `run/progress` notifications. |
| `GETMODELS` | Stores `result` directly as available models cache. |
| Others | Reads `result.status`. `"proposed"` status means findings need resolution; `result.proposed` array lists them. |

---

## Finding Resolution Protocol

The server does not touch files or execute commands. The client is the execution engine.

### Lifecycle

1. Client sends `act` request
2. Model proposes edits/commands via `<edit>`, `<create>`, `<delete>`, `<run>` tags
3. Server parses these into findings and sends `editor/diff` notifications to the client — one per finding, during the turn
4. The `act` RPC response returns with `status: "proposed"` and the full `proposed` array
5. Run is paused until all findings are resolved
6. Client presents each finding (vim diff split) or auto-applies (yolo mode)
7. Client sends `run/resolve` for each finding:
```json
{ "run": "...", "resolution": { "category": "diff", "id": <findingId>, "action": "accepted" } }
```
8. `action` values: `"accepted"`, `"rejected"`, `"modified"`. For commands: also include `output` and `isError`.
9. After last finding is resolved, server auto-resumes the run and may produce more turns

### `ui/prompt` Notification Payload

```json
{ "findingId": 1, "question": "What type of poem?", "options": [{ "label": "Haiku", "description": "Short uplifting haiku" }, { "label": "Other", "description": "None of the above." }], "run": "..." }
```

Options are `{ label, description }` objects. Client extracts `label` for display in `vim.ui.select`. If the server doesn't include an "Other" option, the client appends one. Selecting "Other" opens `vim.ui.input` for freeform text. Resolution:
```json
{ "run": "...", "resolution": { "category": "notification", "id": <findingId>, "action": "responded", "answer": "Haiku" } }
```

### `editor/diff` Notification Payload

```json
{ "findingId": 1, "type": "edit", "file": "src/main.js", "patch": "--- a/src/main.js\n+++ b/src/main.js\n@@ -1,3 +1,3 @@\n..." }
```

### Client-Side Patch Application (diff.lua)

**Interactive mode** (default):
1. Parse udiff via `patch.lua`
2. Read original file, compute proposed content
3. Open original in buffer, create scratch buffer with proposed content
4. `diffthis` on both in a vertical split
5. User accepts (`<leader>ay`) → write proposed content to file, send `run/resolve` accepted
6. User rejects (`<leader>an`) → close split, send `run/resolve` rejected

**Yolo mode** (`AI/yolo` to toggle):
1. Parse and apply udiff immediately via `patch.lua`
2. Write to file, reload buffer
3. Send `run/resolve` accepted automatically

### Notification Ordering

```
act request sent
  → editor/diff (finding 1)
  → editor/diff (finding 2)
  → ...
act RPC response (status: "proposed", proposed: [...])
  ← run/resolve (finding 1)
  ← run/resolve (finding 2)
  → run auto-resumes
  → run/step/completed
```

---

## Client State

Managed as module-level locals in `client.lua`:

| Variable | Type | Purpose |
|---|---|---|
| `background_job` | Job/nil | Plenary.Job handle for the background process |
| `is_initialized` | bool | True after first successful response from server |
| `init_pending` | bool | True while init request is in flight |
| `pending_queue` | string[] | JSON-encoded requests queued before init completes |
| `last_requests` | table | Maps request `id` → `{ method, prompt }` for response correlation |
| `project_path` | string/nil | Absolute path of current project |
| `model_display` | string | Current model display name (alias or actual) |
| `current_run` | string/nil | Active run identifier |
| `available_models` | table | Cached model list from `getModels` RPC. Each entry: `{ alias, actual, display, description?, target? }` |
| `selected_model` | string/nil | Model chosen via `RummyModel`. Consumed (set to nil) on next `ask`/`act`, which sends `model` + `reset=true` to start a new run. |

Managed as module-level field in `commands.lua`:

| Variable | Type | Purpose |
|---|---|---|
| `M._test_command` | string/nil | Saved test shell command for `RummyTest`/`RummyTestAuto` |

---

## File Visibility Model

The visibility system controls what files the model can see and edit. State is managed server-side; the client sends requests to change it.

### Visibility Levels

| Level | Model sees content | Model can edit | Use case |
|---|---|---|---|
| `active` | Yes | Yes | Working files |
| `read_only` | Yes | No | Reference files |
| `mappable` | File existence + symbols only | No | Navigation/context |
| `ignored` | Nothing | No | Excluded from model's view entirely |

### RPC Endpoints

**`fileStatus`** — Query status of a single file.
```json
{ "method": "fileStatus", "params": { "path": "src/main.js" } }
→ { "result": { "path": "...", "visibility": "active", "is_buffered": true, "is_git_ignored": false, "size": 1024 } }
```

**`getFiles`** — Full project tree with visibility status.
```json
{ "method": "getFiles", "params": {} }
→ { "result": [{ "path": "src/main.js", "visibility": "active", "is_buffered": true }, ...] }
```

**`activate` / `readOnly` / `ignore` / `drop`** — Change visibility of a file or glob pattern. These are the canonical mutation methods — one per visibility level.
```json
{ "method": "activate", "params": { "pattern": "src/*.js" } }
{ "method": "readOnly", "params": { "pattern": "README.md" } }
{ "method": "ignore", "params": { "pattern": ".env" } }
{ "method": "drop", "params": { "pattern": "src/old/**" } }
```

---

## Visual Selection Protocol

### Capture Modes

| Vim mode | Behavior |
|---|---|
| `v` (characterwise) | Precise start/end coordinates |
| `V` (linewise) | Full lines, column 1 to line length |
| `<C-V>` (blockwise) | Rectangular extraction per line |

### Envelope Format

**Clean file** (unchanged buffer):
```xml
<selection file="path/to/file.lua" first_row="5" first_col="10" final_row="8" final_col="20">
[TEXT]
</selection>
```

**Modified file** (unsaved changes):
```xml
<selection file="path/to/file.lua" modified="true">
[TEXT]
</selection>
```

### Run/Test Output Packet

After local execution, output is wrapped as:
```xml
<selection command="[resolved_cmd]" type="output">
[STDOUT/STDERR]
</selection>[USER_MESSAGE]
```

---

## UI Architecture

### Floating Window

- Single persistent buffer named "Rummy History"
- `buftype=nofile`, `filetype=markdown`, `modifiable=false`
- 80% width × 80% height, centered, rounded border
- Title reflects current model display name or run label

### Turn Rendering

Turns are rendered with box-drawing fold markers (collision-proof against markdown content):
- `━━ [run_title] ━━` — Level 1, new run boundary
- `── Turn [sequence] ──` — Level 2, individual turn
- `─── [SECTION] ───` — Level 3, content sections
- `──── [SUBSECTION] ────` — Level 4 (DIFFS, REPO)

Sections rendered (in order): HEADERS, SYSTEM, CONTEXT, HISTORY, REQUEST (open), REASONING, CONTENT, REMARK, SUMMARY (open), COMMANDS, USAGE.

Extmarks track turn boundaries for atomic in-place replacement on update.

### Folding

Expression-based (`foldmethod=expr`). Fold markers use box-drawing characters (`━━`, `──`, `───`, `────`) which never collide with markdown content. On new turn render:
1. Close all folds (`zM`)
2. Open current turn header
3. Open sections marked `open=true` (REQUEST, SUMMARY)
4. Set cursor to first open section

---

## Model Selection Design

**Principle**: A model is a property of a run. Changing models means starting a new run.

**Canonical model schema**: `{ alias, actual, display, description?, target? }`. `alias` is the value sent in RPC params. `display` is the human-readable picker label. `actual` is the underlying provider model identifier. Both `getModels` responses and `turn.model` in notifications use this schema.

**Flow**:
1. `:AI/model` (no args) → picker from `available_models` cache
2. `:AI/model sonnet` (with args) → direct selection by name
3. Selection stored as `selected_model` in `client.lua`
4. Next `ask`/`act` call consumes `selected_model` → sends `{ model, reset: true }` in params
5. Server starts a new run with the requested model
6. `selected_model` is cleared after consumption (one-shot)
7. Run naming is server-owned — `RummyRename` sends `run/rename` RPC, `RummyRuns` sends `getRuns` RPC

---

## Usage Tracking

The server sends cumulative totals in `turn.usage` within `run/step/completed` notifications. The client reads `prompt_tokens`, `completion_tokens`, and `cost` directly from this object — no client-side accumulation is needed.

---

## BTW Feature (Run Injection)

`:AI... message` sends `run/inject { run, message }` to the server. This allows injecting a message into the current run without starting a new turn cycle. Requires an active run.

---

## Temperature

Temperature is server-owned. The client sends `setTemperature` / `getTemperature` RPCs. Temperature is only sent during `init`, not on individual `ask`/`act` requests.

---

## Skills

Skills are server-owned. The client queries available skills via `getSkills` RPC. `skill/add` sends only the skill `name` (not the text content). `skill/remove` sends the `name` to remove.

---

## Test Command Design

**Flow**:
1. `:RummyTest <cmd>` or `<leader>at <cmd><CR>` → saves test command for the session
2. `:RummyTest` or `<leader>at<CR>` → runs saved command, captures output, prompts user before sending to model via `act` RPC
3. `:RummyTestAuto` or `<leader>aT` → runs saved command and auto-sends results to model without prompting

Test command is stored as `M._test_command` in `commands.lua` (session-scoped, not persisted).

Output is wrapped in the standard `<selection command="..." type="output">` envelope and sent as an `act` request with the current run context.
