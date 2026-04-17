# Rummy.nvim — Agent Scratchpad

## Principles

* Asynchronous by design — the UI never blocks on server inference
* Fail-fast RPC — background process restarts automatically on connection loss
* Lean Neovim client — all AI logic lives server-side (Rummy service, default port 3044)
* Single source of truth — the server owns runs, state, and naming. The client renders what it's told.
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`
* No fallbacks — one contract, everything breaks visibly on mismatch
* Run = Tab — each run is a tab with a waterfall log, input buffer, and transient splits
* Multi-run — a Neovim instance can have several active runs with independent state

## Log Paths

Logs go to `vim.fn.stdpath("log")`. For the main Neovim instance this is
`~/.local/state/nvim/`. For the demo (`demo.sh`), XDG overrides put logs at
`/tmp/rummy-nvim-demo/state/nvim/rummy_client.log`.

## Architecture

```
state.lua      ← pure state container (per-run state buckets + globals)
transport.lua  ← JSON-RPC send/receive, background job lifecycle
dispatch.lua   ← response/notification routing, updates per-run state, triggers UI
client.lua     ← thin facade re-exporting public API, autocmds
commands.lua   ← user commands, AI metacommand routing, model picker
resolve.lua    ← proposed item resolution with serialized prompt queue
diff.lua       ← vimdiff for file edits (udiff only)
patch.lua      ← udiff parser/applicator
run_tab.lua    ← tab lifecycle, waterfall buffer, layout management
input.lua      ← input buffer for chat-style interaction
stream.lua     ← streaming sh/env output with server RPC
statusline.lua ← statusline provider (per-run aware via tab context)
hud.lua        ← signs, virtual text, toasts
selection.lua  ← visual selection capture
keymaps.lua    ← default keybindings
config.lua     ← configuration defaults
health.lua     ← :checkhealth integration
```

## Server Contract

### RPC Methods

**Protocol**: `init { name, projectRoot }`, `ping`, `discover`
**Models**: `getModels`, `addModel`, `removeModel`
**Entries**: `get { path, run, persist?, readonly? }`, `store { path, run?, persist?, ignore?, clear? }`, `getEntries { pattern?, run? }`
**Runs**: `startRun { model }`, `ask { model, prompt, run? }`, `act { model, prompt, run? }`, `run/resolve`, `run/abort`, `run/config`, `run/rename`, `run/inject`, `getRuns`, `getRun`
**Skills**: `skill/add { run, name }`, `skill/remove { run, name }`, `getSkills { run }`, `listSkills`
**Personas**: `persona/set { run, name? }`, `listPersonas`
**Streaming**: `stream { run, path, channel, chunk }`, `stream/completed { run, path, exit_code?, duration? }`, `stream/aborted { run, path, reason?, duration? }`

### Notifications

- `run/progress` — `{ run, turn, status }` — thinking, processing, retrying
- `run/state` — `{ run, turn, status, summary, history[], telemetry }` — HTTP status codes
- `run/proposal` — `{ run, proposed[] }` — items needing user approval
- `ui/render` — `{ text, append }`
- `ui/notify` — `{ text, level }`

### Status codes

`100` queued, `102` running, `200` completed, `202` proposed, `499` aborted, `500` failed

### Field names

`body` (not value), `attributes` (not meta). Tool type derived from path scheme (`set://` → `set`).

---

## Multi-Run Refactor

Single refactor. Steps are ordered and depend on prior steps. Each step lists
exactly which files change so a compacted agent can pick up mid-refactor.

### Step 1: Delete dead code ✓

Deleted ui.lua, 7 modal test files, helpers.lua. Rerouted `ui/render` dispatch to log.

### Step 2: Per-run state in state.lua ✓

Replaced singleton run fields with `run_states[alias]` buckets. Added `rename_run()`.
Removed `reset_run_stats()`. All getters/setters take `alias` as first arg.

### Step 3: Dispatch writes to per-run buckets ✓

All notification handlers write to `state.*_run(params.run, ...)`. No notification
sets `current_run`. `handle_error` guards against nil run.

### Step 4: Statusline reads from focused run ✓

Resolves run via `run_tab.current_alias() or vim.b.rummy_run or state.get_current_run()`.
Reads all telemetry from per-run state.

### Step 5: run_tab reads from per-run state ✓

`build_run_tag` and `update_status` pass alias to state getters.

### Step 6: Commands use buffer-local run ✓

`active_run()` = `run_tab.current_alias() or vim.b.rummy_run or client.get_current_run()`.
All 15+ command handlers use `active_run()`. Client config methods accept optional `run`.

### Step 7: Buffer→run association ✓

`vim.b.rummy_run` stores the run alias per buffer. Set by `resolve_run_then` and
`RummyRuns` on the originating buffer after run resolution. Statusline reads it.

### Step 8: Tests updated ✓

dispatch_spec: assertions use `state.get_run_*(RUN)`. Multi-run clobber test added.
command_sanity: `before_each` clears `vim.b.rummy_run` and closes all tabs.
All 86 tests pass.

### Step 9: Update rockspec ✓

Removed `rummy.ui`, added `rummy.run_tab`, `rummy.input`, `rummy.stream`.

### Step 10: Update documentation ✓

Rewrote `doc/rummy.txt` and `README.md`. Removed all modal references. Added
multi-run section. Updated architecture, keybindings, commands, statusline docs.
