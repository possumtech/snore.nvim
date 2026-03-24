# ARCHITECTURE.md

Comprehensive architectural design document for rummy.nvim.

## Overview

rummy.nvim is a thin Neovim client for the Rummy agent service. All AI logic lives server-side. The plugin handles: user input capture, RPC transport, UI rendering, and local state (labels, context).

### Module Map

| Module | Role |
|---|---|
| `init.lua` | Entry point. Calls `commands.setup()`, `ui.setup()`, `events.setup()`. |
| `client.lua` | RPC client. Spawns background process, sends JSON-RPC 2.0, dispatches responses. |
| `background_client.lua` | Isolated headless nvim process. WebSocket bridge to Rummy server (port 3045). |
| `commands.lua` | All `:Rummy*` and `:AI` command registration. Thin wrappers over `client.send()`. |
| `ui.lua` | Floating window modal. Markdown rendering with atomic turn replacement and folding. |
| `storage.lua` | Label↔RunId persistence. JSON file at `stdpath("data")/rummy_labels.json`. |
| `selection.lua` | Visual selection capture. Outputs `<selection>` XML envelope. |
| `keymaps.lua` | Polite default keybindings. Only applied on explicit `apply_default_keymaps()`. |
| `diff.lua` | Diff accept/reject/navigate. Thin wrapper over `client.send_async()` notifications. |
| `context.lua` | Context management functions. **FIXME: Dead module. Never called by commands.lua. Commands send RPC directly with different method names (`activate` vs `context/add`). Decide: use this module or delete it.** |
| `events.lua` | Reserved stub. Empty `setup()`. |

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
| `RummyClear` | 0 | — | — | Reset session. **FIXME: Does not clean up storage labels. Should it delete the label for the current run? Or leave labels as persistent history?** |
| `RummyStop` | 0 | — | — | Interrupt current generation |
| `RummyModel` | 0 | — | — | Select model. **FIXME: Currently sends `setModel` RPC. Design decision: selecting a model should set `preferred_model` on the client and create a new run on next ask/act, not mutate the current run. Needs `nargs = "?"` to accept direct model name.** |
| `RummyPersona` | 0 | — | — | Pick persona from `~/.rummy/personas/*.md` |
| **Run Management** |
| `RummyName` | `?` | — | — | Label current run, or show current label if no arg |
| `RummyRuns` | 0 | — | — | List labeled runs, select to switch |
| `RummyRename` | `+` | — | — | Rename a label: `RummyRename <old> <new>` |
| `RummyDelete` | 1 | — | — | Delete a label |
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
| **Meta** |
| `RummyInit` | 0 | — | — | Initialize project connection |
| `RummyPing` | 0 | — | — | Ping the server |
| `RummyTest` | `?` | yes | — | Execute test command, capture output, send to server |
| `RummyNextTask` | 0 | — | — | **FIXME: Remove. No longer planned.** |

---

## Keymaps

### Registered Keymaps (source of truth: `keymaps.lua`)

All keymaps are polite — only applied via `require("rummy").apply_default_keymaps()`.

| Mode | Keybinding | Maps to | Description |
|---|---|---|---|
| **Interaction** |
| n | `<leader>aa` | `:AI<CR>` | Toggle Modal |
| n | `<leader>a?` | `:AI? ` | Ask Mode (leaves cmdline open) |
| n | `<leader>a:` | `:AI: ` | Act Mode (leaves cmdline open) |
| n | `<leader>a!` | `:AI! ` | Run Mode (leaves cmdline open) |
| v | `<leader>a?` | `:<C-U>AI? ` | Ask with visual selection |
| v | `<leader>a:` | `:<C-U>AI: ` | Act with visual selection |
| v | `<leader>a!` | `:<C-U>AI! ` | Run with visual selection |
| **Session** |
| n | `<leader>aX` | `:AI/clear<CR>` | Clear Session |
| n | `<leader>ax` | `:AI/stop<CR>` | Stop Generation |
| n | `<leader>ap` | `:RummyPersona<CR>` | Select Persona |
| n | `<leader>am` | `:RummyModel<CR>` | Select Model |
| **Context** |
| n | `<leader>aA` | `:RummyActive<CR>` | Set Active |
| n | `<leader>aI` | `:RummyIgnore<CR>` | Set Ignored |
| n | `<leader>aR` | `:RummyReadOnly<CR>` | Set ReadOnly |
| n | `<leader>aD` | `:RummyDrop<CR>` | Drop from Context |
| **Diff** |
| n | `<leader>ay` | `:RummyAccept<CR>` | Accept Change |
| n | `<leader>an` | `:RummyReject<CR>` | Reject Change |
| n | `<leader>a]` | `:RummyNext<CR>` | Next Diff |
| n | `<leader>a[` | `:RummyPrev<CR>` | Prev Diff |
| **Meta** |
| n | `<leader>at` | `:AI/tree<CR>` | **FIXME: No `RummyTree` command registered. Keymap is dead. Either implement or remove.** |
| n | `<leader>aT` | `:AI/Tree<CR>` | **FIXME: No `RummyFullTree` command registered. Keymap is dead. Either implement or remove.** |
| n | `<leader>aN` | `:RummyNextTask<CR>` | **FIXME: Remove. No longer planned.** |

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

| Subcommand | Routes to | Status |
|---|---|---|
| `AI/init` | `RummyInit` | ✓ |
| `AI/ping` | `RummyPing` | ✓ |
| `AI/model` | `RummyModel` | ✓ |
| `AI/files` | `RummyFiles` | ✓ |
| `AI/active` | `RummyActive` | ✓ |
| `AI/readOnly` | `RummyReadOnly` | ✓ |
| `AI/ignore` | `RummyIgnore` | ✓ |
| `AI/drop` | `RummyDrop` | ✓ |
| `AI/test` | `RummyTest` | ✓ |
| `AI/status` | `RummyStatus` | ✓ |
| `AI/persona` | `RummyPersona` | ✓ |
| `AI/name` | `RummyName` | ✓ |
| `AI/runs` | `RummyRuns` | ✓ |
| `AI/rename` | `RummyRename` | ✓ |
| `AI/delete` | `RummyDelete` | ✓ |
| `AI/clear` | *(not in map)* | **FIXME: Works via fallback (`RummyClear`), but should be explicit in the routing map for clarity.** |
| `AI/stop` | *(not in map)* | **FIXME: Same — works via fallback, should be explicit.** |
| `AI/accept` | *(not in map)* | **FIXME: Same.** |
| `AI/reject` | *(not in map)* | **FIXME: Same.** |
| `AI/next` | *(not in map)* | **FIXME: Same.** |
| `AI/prev` | *(not in map)* | **FIXME: Same.** |
| `AI/tree` | *(not in map)* | **FIXME: Falls through to `RummyTree` which doesn't exist. Dead route.** |

---

## RPC Protocol

### Transport

Client (client.lua) → JSON-RPC over stdin/stdout → Background process (background_client.lua) → WebSocket (RFC 6455) → Rummy server (port 3045).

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

### Client → Server Methods

| Method | Type | Params | Sent by |
|---|---|---|---|
| `init` | request | `projectPath`, `projectName`, `clientId`, `projectBufferFiles` | `RummyInit` / auto on first send |
| `ask` | request | `prompt`, `projectBufferFiles`, `runId?`, `noContext?`, `reset?`, `fork?` | `RummyAsk` and variants |
| `act` | request | same as ask | `RummyAct`, `RummyRun` |
| `test` | request | `prompt` (selection XML) | `RummyTest` |
| `clear` | request | — | `RummyClear` |
| `stop` | request | — | `RummyStop` |
| `ping` | request | — | `RummyPing` |
| `getModels` | request | — | `RummyModel` (when cache empty) |
| `setModel` | request | `model` | **FIXME: Remove. Model selection should set `preferred_model` client-side and start a new run, not mutate the current run via RPC.** |
| `getFiles` | request | — | `RummyFiles` |
| `fileStatus` | request | `path` | `RummyStatus` |
| `persona` | request | `text` | `RummyPersona` |
| `next_task` | request | — | **FIXME: Remove with `RummyNextTask`.** |
| `activate` | request | `pattern` | `RummyActive` |
| `readOnly` | request | `pattern` | `RummyReadOnly` |
| `ignore` | request | `pattern` | `RummyIgnore` |
| `drop` | request | `pattern` | `RummyDrop` |
| `diff/accept` | notification | — | `RummyAccept` |
| `diff/reject` | notification | — | `RummyReject` |
| `diff/next` | notification | — | `RummyNext` |
| `diff/prev` | notification | — | `RummyPrev` |

**FIXME: `context.lua` defines `context/add` and `context/tree` methods that are never used. `commands.lua` sends `activate`/`readOnly`/`ignore`/`drop` directly. Reconcile or delete `context.lua`.**

### Server → Client Methods

| Method | Params | Handler |
|---|---|---|
| `run/step/completed` | `runId`, `turn`, `model` | Updates `current_run_id`, auto-labels run, renders turn in UI |
| `run/step/user_prompt` | `runId`, `default` | Prompts user via `vim.ui.input`, sends `run/step/response` back |
| `run/progress` | `status`, `model` | Updates status echo in cmdline |
| `ui/render` | `text`, `append` | Renders text in history modal |
| `ui/notify` | `text`, `level` | Sends `vim.notify` |
| `editor/diff` | diff params | Renders diff as synthetic turn |

### Response Dispatch (by original request method)

| Original method | Response handling |
|---|---|
| `INIT` | Extracts `model.alias`/`model.actual` for display. Extracts `availableModels` or `models` into cache. |
| `GETMODELS` | Stores `result` directly as available models cache. |
| Others | Reads `result.status` for lightweight status logging. |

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
| `current_run_id` | string/nil | Active run identifier |
| `available_models` | table | Cached model list from server |
| *(missing)* | | **FIXME: Need `preferred_model` field. Set by `RummyModel` selection. Included in `ask`/`act` params as `model`. Cleared on reset/clear.** |

---

## Persistence (storage.lua)

### Storage File

`stdpath("data")/rummy_labels.json` — one JSON file for all projects.

### Schema

```json
{
  "/absolute/project/path/": {
    "label_to_run": { "Sonnet": "run-uuid-123", "Opus": "run-uuid-456" },
    "run_to_label": { "run-uuid-123": "Sonnet", "run-uuid-456": "Opus" }
  }
}
```

### API

| Function | Description |
|---|---|
| `get_label(run_id)` | Returns label string or nil |
| `set_label(run_id, label)` | Bidirectional write. Handles remapping if run already had a label. |
| `get_run_id(label)` | Lookup run from label |
| `list_labels()` | All labels for current project, sorted |
| `delete_label(label)` | Remove label and its run mapping |
| `generate_auto_label(model_alias, is_fork, parent_id)` | Generates unique label: `Model`, `Model2`, `ModelFork`, `ModelFork2`, etc. |

**FIXME: `RummyClear` sends `clear` RPC but does not clean up the label for `current_run_id` from storage. Should clearing a session also remove or archive the label? Current behavior: orphaned labels accumulate.**

**FIXME: No bulk cleanup. If the server loses a run, the label persists forever. Consider a `storage.prune()` or reconciliation on init.**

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
→ { "result": { "path": "src/main.js", "visibility": "active", "is_buffered": true, "is_git_ignored": false, "size": 1024 } }
```

**`updateFiles`** — Override visibility of one or more files. This is the only way to change a file's state.
```json
{ "method": "updateFiles", "params": { "files": [{ "path": "src/config.js", "visibility": "read_only" }] } }
```

**`getFiles`** — Full project tree with visibility status.
```json
{ "method": "getFiles", "params": {} }
→ { "result": [{ "path": "src/main.js", "visibility": "active", "is_buffered": true }, ...] }
```

**FIXME: The client commands `RummyActive`/`RummyReadOnly`/`RummyIgnore`/`RummyDrop` send `activate`/`readOnly`/`ignore`/`drop` as individual RPC methods with `{ pattern }`. The visibility spec above defines `updateFiles` as the single mutation endpoint. These need to be reconciled with the actual server API.**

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

### Run Mode Output Packet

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

Turns are rendered as markdown with hierarchical headers:
- `# Run: [run_id]` — Level 1, new run boundary
- `## Turn: [sequence]` — Level 2, individual turn
- `### [SECTION]` — Level 3, content sections

Sections rendered (in order): HEADERS, SYSTEM, CONTEXT, HISTORY, REQUEST (open), REASONING, CONTENT, REMARK, SUMMARY (open), COMMANDS, USAGE.

Extmarks track turn boundaries for atomic in-place replacement on update.

### Folding

Expression-based (`foldmethod=expr`). On new turn render:
1. Close all folds (`zM`)
2. Open current turn header
3. Open sections marked `open=true` (REQUEST, SUMMARY)
4. Set cursor to first open section

---

## Model Selection Design

**Decision**: Selecting a model sets a client-side `preferred_model`. The next `ask`/`act` call includes `model` in its params. The server creates a new run with that model. No `setModel` RPC.

**Flow**:
1. `:AI/model` (no args) → picker from `available_models` cache
2. `:AI/model sonnet` (with args) → direct selection by name
3. Selection sets `preferred_model` on client
4. Next `ask`/`act` includes `{ model: preferred_model }` in params
5. Server starts a new run with the requested model
6. Auto-label reflects the new model name

**FIXME: Not yet implemented. Current code sends `setModel` RPC. Needs: `preferred_model` client state, `nargs = "?"` on `RummyModel`, model param injection in `ask`/`act`/`run` flows.**
