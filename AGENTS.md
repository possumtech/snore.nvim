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

### Step 1: Delete dead code

Remove ui.lua and all code/tests that depend on it.

**Delete files:**
- [ ] `lua/rummy/ui.lua` (356 lines — floating modal, `render_run_detail`, `on_run_state`, `toggle`)
- [ ] `tests/rummy/ui_fold_spec.lua` (tests `_G.RummyFoldExpr` from modal)
- [ ] `tests/rummy/run_ui_spec.lua` (tests `ui.render_run_detail`)
- [ ] `tests/rummy/folding_analysis_spec.lua` (tests modal fold levels)
- [ ] `tests/rummy/repro_crash_spec.lua` (tests `ui.render_run_detail` with nil values)
- [ ] `tests/rummy/structural_integrity_spec.lua` (tests modal rendering structure)
- [ ] `tests/rummy/server_payload_spec.lua` (tests `render_run_detail` with server payloads)

**Clean references:**
- [ ] `tests/rummy/helpers.lua` — remove `make_detail()`, `get_buffer_text()`, `get_buffer_lines()` and any modal-specific helpers. Keep generic test utilities.
- [ ] `lua/rummy/init.lua` — remove any `require("rummy.ui")` if present
- [ ] `lua/rummy/dispatch.lua` — remove any `require("rummy.ui")` references (check `ui/render` handler — if it calls `ui.render`, reroute or remove)

**Verify:** `make test` passes with all modal code gone.

### Step 2: Per-run state in state.lua

Replace global singleton run fields with a keyed table.

**Modify:** `lua/rummy/state.lua`

- [ ] Add `local run_states = {}` table
- [ ] Each entry: `{ model, status, turn, status_text, tokens_in, tokens_out, turn_tokens, cost, context_effective, context_max, model_display }`
- [ ] Add `M.get_run_state(alias)` — returns the bucket for a run, creates if missing
- [ ] Add per-run getters/setters: `M.get_run_model(alias)`, `M.set_run_model(alias, val)`, etc.
- [ ] Keep `current_run` as "which run the user is focused on" (set by tab focus and explicit user action, NOT by server notifications)
- [ ] Keep global `model_display` as a convenience for statusline/notifications (set from the focused run's state)
- [ ] Remove `M.reset_run_stats()` — per-run buckets persist independently, no need to wipe on switch
- [ ] Remove old singleton fields: `run_model`, `run_status`, `run_turn`, `run_status_text`, `run_tokens_in`, `run_tokens_out`, `turn_tokens`, `run_cost`, `context_effective`, `context_max`

**Verify:** File compiles. Old getters/setters removed. New API exposed.

### Step 3: Dispatch writes to per-run buckets

Update dispatch.lua to use the new per-run state API.

**Modify:** `lua/rummy/dispatch.lua`

- [ ] `handle_run_state(params)` — write all telemetry to `state.get_run_state(params.run)` instead of global setters. Do NOT call `state.set_current_run(params.run)`. Do NOT call `state.reset_run_stats()`.
- [ ] `handle_run_progress(params)` — same: write to `state.get_run_state(params.run)`. Do NOT set `current_run`.
- [ ] `handle_run_proposal(params)` — do NOT set `current_run`. Just process proposals with explicit `run`.
- [ ] `handle_response` GETRUN branch — write to per-run bucket. Set `current_run` here (user explicitly requested this run).
- [ ] `handle_response` RUN/RENAME branch — migrate bucket from old alias to new alias in `run_states`.
- [ ] `handle_response` fallback status branch — write status to per-run bucket using `result.run`.
- [ ] `handle_error` — write error to the focused run's bucket (use `state.get_current_run()`).
- [ ] Update `model_display` reads — `safe_echo` and HUD calls that show model name should read from the notification's run bucket, not global.
- [ ] Update `redraw_statusline` — still triggers global redraw (statusline reads from focused run).

**Verify:** Notifications for run A don't corrupt run B's state. `make test` passes.

### Step 4: Statusline reads from focused run

**Modify:** `lua/rummy/statusline.lua`

- [ ] `M.text()` — resolve run via `run_tab.current_alias() or state.get_current_run()`. Read all telemetry from `state.get_run_state(alias)` instead of global getters.
- [ ] Remove all `client.get_run_*()` calls — replace with per-run reads.
- [ ] Handle nil alias gracefully (no run focused → empty statusline).

**Verify:** Statusline shows correct data when switching between run tabs.

### Step 5: run_tab reads from per-run state

**Modify:** `lua/rummy/run_tab.lua`

- [ ] `build_run_tag(alias)` — read model, tokens, cost from `state.get_run_state(alias)` instead of global getters.
- [ ] `update_status(alias, status, turn)` — read cost from `state.get_run_state(alias)`.
- [ ] `refresh_run_tag(tab, alias)` — already correct (calls `build_run_tag`).

**Verify:** Each run tab shows its own telemetry, not the last-updated run's.

### Step 6: Commands use tab-local run

Every command handler must prefer the tab's run over global state.

**Modify:** `lua/rummy/commands.lua`

- [ ] Add helper at top of file: `local function active_run() return require("rummy.run_tab").current_alias() or require("rummy.client").get_current_run() end`
- [ ] `build_request_params(opts)` — accept optional `run` parameter. Use it instead of `client.get_current_run()`.
- [ ] `resolve_run_then(callback)` — already checks `run_tab.current_alias()` first. Verify callback receives `(alias, model)` and callers use them.
- [ ] Replace every bare `client.get_current_run()` call in command handlers with `active_run()`:
  - [ ] `RummyRename` (line ~289)
  - [ ] `RummyTest` / `RummyTestAuto` (lines ~330, ~348)
  - [ ] `RummyPersona` (line ~447)
  - [ ] `RummySkill` (line ~470)
  - [ ] `RummyStop` (line ~525)
  - [ ] `RummyClear` (line ~536)
  - [ ] `RummyTempUp` / `RummyTempDown` (lines ~552, ~564)
  - [ ] `RummyActive` / `RummyReadOnly` / `RummyIgnore` (lines ~585, ~596, ~607)
  - [ ] `AI` metacommand BTW inject (line ~637)
- [ ] `RummyToggle` — if on run tab, go to previous tab. If not, focus `active_run()`'s tab.

**Modify:** `lua/rummy/client.lua`

- [ ] `context_up()`, `context_down()`, `context_reset()` — add optional `run` parameter, fall back to `state.get_current_run()`.
- [ ] `set_temperature()` — add optional `run` parameter.
- [ ] `query_skills()` — add optional `run` parameter.

**Modify:** `lua/rummy/keymaps.lua`

- [ ] `<leader>aR` rename keymap (line ~31) — use `run_tab.current_alias() or client.get_current_run()` instead of bare `client.get_current_run()`.

**Verify:** Commands on a run tab target that tab's run. Commands from file buffers fall back to global. `make test` passes.

### Step 7: current_run set only by user action

Ensure `current_run` reflects user intent, not server chatter.

**Audit and fix these write sites:**
- [ ] `dispatch.handle_run_state` — must NOT set `current_run` (done in step 3)
- [ ] `dispatch.handle_run_progress` — must NOT set `current_run` (done in step 3)
- [ ] `dispatch.handle_run_proposal` — must NOT set `current_run` (done in step 3)
- [ ] `commands.lua` `resolve_run_then` callback — SHOULD set `current_run` (user chose this run)
- [ ] `commands.lua` `pick_model_then` callback — SHOULD set `current_run` (user created this run)
- [ ] `commands.lua` `RummyRuns` picker — SHOULD set `current_run` (user selected this run)
- [ ] `commands.lua` `RummyClear` — SHOULD clear `current_run` if clearing the focused run
- [ ] Tab focus — when user switches to a run tab, set `current_run` to that tab's alias. Add `TabEnter` autocmd in `run_tab.lua` or `client.lua`.

**Verify:** Switching tabs updates `current_run`. Background notifications don't change it.

### Step 8: Delete stale tests, update valid ones

**Delete files:**
(Already done in step 1 — modal tests. This step covers updating the survivors.)

**Modify:** `tests/rummy/helpers.lua`
- [ ] Remove modal-specific helpers (`make_detail`, modal buffer lookups)
- [ ] Add run_tab test helpers if needed (e.g., `create_test_tab(alias)`)

**Modify:** `tests/rummy/dispatch_spec.lua`
- [ ] Update state assertions to use per-run API: `state.get_run_state(alias).status` instead of `client.get_run_status()`
- [ ] Add multi-run test: two `run/state` notifications for different runs don't clobber each other
- [ ] Verify `current_run` is NOT set by notifications

**Modify:** `tests/rummy/command_sanity_spec.lua`
- [ ] Update `RummyToggle` test for tab-based behavior
- [ ] Add test: command invoked on a run tab uses that tab's run
- [ ] Update state setup to use per-run API

**Modify:** `tests/rummy/full_chain_spec.lua`
- [ ] Verify per-run state after notification, not global state

**Modify:** `tests/rummy/model_selection_spec.lua`
- [ ] Remove any modal-specific assertions
- [ ] Verify model picker still works with per-run state

**Keep unchanged:**
- `tests/rummy/patch_spec.lua` — pure utility, no run coupling
- `tests/rummy/selection_spec.lua` — pure utility
- `tests/rummy/e2e_offline_spec.lua` — transport-level
- `tests/rummy/rummy_spec.lua` — basic setup
- `tests/live_e2e_spec.lua` — live e2e, uses commands (will inherit fixes)
- `tests/scenario_e2e_spec.lua` — scenario e2e
- `tests/minimal_init.lua` — test harness

**Verify:** `make test` passes. `make e2e` passes against live server.

### Step 9: Update rockspec

**Modify:** `rummy.nvim-0.2.0-1.rockspec`
- [ ] Remove `["rummy.ui"]` module entry
- [ ] Add `["rummy.run_tab"]`, `["rummy.input"]`, `["rummy.stream"]` module entries
- [ ] Verify all modules listed match files on disk

### Step 10: Update documentation

**Rewrite:** `doc/rummy.txt`
- [ ] Features section: replace "Foldable history modal" with "Run tabs with XML waterfall log and chat input"
- [ ] Quick Start: replace `<leader>aa Toggle history modal` with `<leader>aa Toggle run tab` (or `<leader>ar Switch run`)
- [ ] Commands: update `RummyToggle` description from "Toggle the history modal" to "Toggle run tab focus"
- [ ] Commands: add `RummyRuns` description — "Pick a run, open/create its tab"
- [ ] Keybindings: update `aa` from "Toggle modal" to "Toggle run tab"
- [ ] Keybindings: update `ar` from "Switch run" to "Switch/recover run tab"
- [ ] Architecture module map: remove `ui.lua`, add `run_tab.lua`, `input.lua`, `stream.lua`. Remove "with memoization" from statusline.
- [ ] Highlight groups: remove Modal section (`RummyRunHeader`, `RummyBlock_*`)
- [ ] Add section about multi-run: each run is a tab, commands target the focused tab's run

**Rewrite:** `README.md`
- [ ] Features: replace "Foldable history modal" with "Run tabs with XML waterfall and chat input"
- [ ] Quick Start: replace `<leader>aa Toggle history modal` with `<leader>ar Switch run`
- [ ] Keybindings table: update `aa` and `ar` descriptions
- [ ] Development module tree: remove `ui.lua`, add `run_tab.lua`, `input.lua`, `stream.lua`. Remove "with memoization" from statusline.

**Verify:** `doc/rummy.txt` and `README.md` match actual behavior. No references to modal, `render_run_detail`, `RummyFoldExpr`, or `ui.lua`.
