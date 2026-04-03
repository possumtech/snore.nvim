# Rummy.nvim — Agent Scratchpad

## Principles

* Asynchronous by design — the UI never blocks on server inference
* Fail-fast RPC — background process restarts automatically on connection loss

* Lean Neovim client — all AI logic lives server-side (Rummy service, default port 3044)
* Single source of truth — the server owns runs, state, and naming. The client renders what it's told.
* One renderer, one data shape — the modal renders exclusively from `getRun` responses
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`

## Architecture TODO

Priority order. Each item is a discrete, shippable change.

### 1. ~~Extract `resolve_proposed` into its own module~~ DONE

- [x] New `lua/rummy/resolve.lua` module
- [x] All tool-type handlers extracted with serialized prompt queue
- [x] `resolve.abort()` wired into RummyStop and RummyClear

### 2. ~~Scope wizard callback state~~ DONE

- [x] Added per-request `callback` parameter to `client.send(method, params, is_notification, callback)`
- [x] Callbacks stored in `last_requests[id]` and invoked by `handle_response` — scoped to request, not module
- [x] Wizard uses chained `send` callbacks: `startRun` → `run/rename` → first save
- [x] Eliminated all global callback fields (`_startrun_callback`, `_rename_callback`, `_context_callback`)
- [x] `context_up`/`context_down` also converted to per-request callbacks

### 3. ~~Split client.lua~~ DONE

- [x] `state.lua` — pure state container, getters/setters, no side effects (95 lines)
- [x] `dispatch.lua` — all response/notification handlers, updates state, triggers UI (230 lines)
- [x] `transport.lua` — normalize, log, background job, send/flush/init/stop (145 lines)
- [x] `client.lua` — thin facade re-exporting public API, autocmds, actions (130 lines)
- [x] `query_skills` converted from global `_skill_callback` to per-request callback
- [x] All tests pass

### 4. ~~Test overhaul~~ DONE

- [x] All 7 UI test files migrated from `render_run_state` to `render_run_detail` with `getRun` shape
- [x] Shared `tests/rummy/helpers.lua` with `make_detail` builder and buffer accessors
- [x] Content assertions: verify run header format, summary text, telemetry values, history entries, section presence/absence
- [x] Crash prevention: vim.NIL in all fields, telemetry fields, history entry fields, nil context
- [x] Removed redundant test files (soup_spec, structured_ui_spec) — consolidated into structural_integrity and repro_crash
- [x] Removed `render_run_state` compat shim — zero callers remain
- [x] 14 test files, 117 tests, 0 failures

### 5. ~~Modal live-view throttling~~ DONE

- [x] `on_run_state` debounces `getRun` fetches at 500ms — rapid notifications coalesce into one fetch
- [x] Explicit toggle open fetches immediately (no debounce on user action)
- [x] Timer properly cleaned up on each new notification and on fire

## Server Contract

### RPC Methods (from discover)

**Session**: `init`, `ping`, `discover`
**Models**: `getModels`, `getModelInfo`
**Files**: `getFiles`, `fileStatus` (`{ pattern }` → `[{ path, state, turn }]`), `activate`, `readOnly`, `ignore`, `drop`
**Runs**: `startRun`, `ask`, `act`, `run/resolve`, `run/abort`, `run/rename`, `run/inject`, `getRuns`, `getRun`
**Config**: `systemPrompt`, `persona`, `skill/add`, `skill/remove`, `getSkills`, `setTemperature`, `getTemperature`, `setContextLimit`, `getContext`

### Notifications (server → client)

- `run/progress` — `{ run, turn, status, model? }` — lightweight status updates
- `run/state` — `{ run, turn, status, summary, history[], unknowns[], proposed[], telemetry }` — full turn snapshot
- `ui/render` — `{ text, append }` — direct buffer content
- `ui/notify` — `{ text, level }` — vim.notify passthrough

### Proposed item types

- `write` — file edit/create with patch (routes to diff.lua)
- `create` — new file with full content (routes to diff.lua)
- `delete` — file deletion (`meta.path`)
- `move` — file move (`meta.from`, `meta.to`, `meta.isMove=true`)
- `copy` — file copy (`meta.from`, `meta.to`, `meta.isMove=false`)
- `env` / `run` — shell command execution (`meta.command`)
- `ask_user` — model asks user a question (`meta.question`, `meta.options[]`)

### Resolution contract

`run/resolve { run, resolution: { path, action: "accept"|"reject", output? } }`

### File states

Server returns `state` field: `full` (editable) or `symbols` (read-only). Client maps: `full` → `active`, `symbols` → `read_only`.

### Run status state machine

`queued` → `running` → `proposed` | `completed` | `failed` | `aborted`
`proposed` → `running` | `completed` | `aborted`

## Decided Against

- ~~RummyRalph / AI/ralph~~ — removed
- ~~RummyNextTask / AI/next_task~~ — removed
- ~~RummySave / RummyLoad~~ — replaced by server-managed runs
- ~~setModel RPC~~ — model selection creates a new run instead
- ~~RummyTree / RummyFullTree~~ — replaced by RummyTest / RummyTestAuto
- ~~context.lua module~~ — dead code, commands.lua sends RPC directly
- ~~diff/accept, diff/reject RPCs~~ — replaced by `run/resolve` and `run/abort`
- ~~Client-side temperature/model storage~~ — server-owned via RPCs

## Known Server Issues

- `getRun` returns `turn: null` — `runs.next_turn` not being incremented. History entries have correct per-entry turn values.
- `getRuns` scoped by `session_id` — runs from previous connections invisible. Should scope by `project_id`.

## Code of Conduct

behavioral rules

1. **UI Never Blocks** — All server communication is async. The modal renders immediately from local state; never wait for RPC.
2. **Fail Fast, Recover Silent** — Transport errors trigger automatic reconnect. Log once, don't spam notifications.
3. **Server is Source of Truth** — Never cache run state longer than a render cycle. Trust `getRun` responses exclusively.
4. **Explicit Over Magic** — No default keymaps unless `apply_default_keymaps()` called. No hidden side effects on buffer changes.
5. **Minimal Client Logic** — The client is a thin renderer. No AI decision-making, no prompt templating, no tool execution.
6. **Graceful Degradation** — If server unavailable, show disconnected state. If run missing, show empty state. Never crash.
7. **One Renderer Path** — All UI flows through `ui.lua`. No ad-hoc buffer manipulation in command handlers.
8. **Clean Lifecycle** — Every `startRun` has a matching `run/abort` or `run/resolve`. Timers and callbacks cleaned up on module reset.
