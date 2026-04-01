# Rummy.nvim — Agent Scratchpad

## Principles

* Lean Neovim client — all AI logic lives server-side (Rummy service, default port 3044)
* Single source of truth — the server owns runs, state, and naming. The client renders what it's told.
* One renderer, one data shape — the modal renders exclusively from `getRun` responses
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`

## Architecture TODO

Priority order. Each item is a discrete, shippable change.

### 1. Extract `resolve_proposed` into its own module

`client.lua` is a monolith. The `resolve_proposed` function handles write, create, delete, move, copy, env, run, ask_user — each with its own confirmation flow. Multiple concurrent `vim.ui.select`/`vim.ui.input` calls from rapid proposed items is undefined behavior in Neovim.

- [ ] New `lua/rummy/resolve.lua` module
- [ ] Move all tool-type handlers (write, create, delete, move, copy, env, run, ask_user) out of client.lua
- [ ] Add a prompt queue so confirmations serialize instead of stacking
- [ ] Wizard and yolo auto-accept checks stay in the resolver, not client.lua

### 2. Scope wizard callback state

The wizard's `startRun` → `rename` → first save chain uses `client._startrun_callback` and `client._rename_callback` — module-level mutable fields. Two concurrent wizards clobber each other.

- [ ] Move callback state into the wizard's `enchanted[buf]` table
- [ ] Use a per-wizard response handler pattern instead of global client fields
- [ ] Consider: should the wizard use `run/inject` for subsequent turns instead of `act` with a run alias?

### 3. Split client.lua

Current client.lua handles transport, state, dispatch, and coordination. Split into:

- [ ] `transport.lua` — send/receive, background job lifecycle, JSON-RPC framing
- [ ] `state.lua` — run state, model state, telemetry, context tracking
- [ ] `dispatch.lua` — response/notification routing
- [ ] `client.lua` — thin facade re-exporting the public API

### 4. Test overhaul

Tests reference `render_run_state` through a compat shim. They test "doesn't crash" but not "renders the right content." Wizard tests mock everything including `vim.ui.select`.

- [ ] Update UI tests to use `render_run_detail` directly with `getRun` response shape
- [ ] Add assertions for actual rendered content, not just absence of errors
- [ ] Test the resolve prompt queue (once extracted)
- [ ] Remove the `render_run_state` compat shim after tests are migrated

### 5. Modal live-view vs inspector mode

The modal is both a live run viewer (polls `getRun` on every `run/state`) and an on-demand inspector (via `getRuns` picker). These are different UX modes sharing one buffer.

- [ ] Consider: throttle `getRun` polls during active runs (every N seconds, not every notification)
- [ ] Consider: visual indicator of whether the modal is showing live data or a historical snapshot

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
