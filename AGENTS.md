# Rummy.nvim — Agent Scratchpad

## Principles

* Asynchronous by design — the UI never blocks on server inference
* Fail-fast RPC — background process restarts automatically on connection loss
* Lean Neovim client — all AI logic lives server-side (Rummy service, default port 3044)
* Single source of truth — the server owns runs, state, and naming. The client renders what it's told.
* One renderer, one data shape — the modal renders exclusively from `getRun` responses
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`
* No fallbacks — one contract, everything breaks visibly on mismatch

## Log Paths

Logs go to `vim.fn.stdpath("log")`. For the main Neovim instance this is
`~/.local/state/nvim/`. For the demo (`demo.sh`), XDG overrides put logs at
`/tmp/rummy-nvim-demo/state/nvim/rummy_client.log`.

## Architecture

```
state.lua      ← pure state container (getters/setters, no side effects)
transport.lua  ← JSON-RPC send/receive, background job lifecycle
dispatch.lua   ← response/notification routing, updates state, triggers UI
client.lua     ← thin facade re-exporting public API, autocmds
commands.lua   ← user commands, AI metacommand routing, model picker
resolve.lua    ← proposed item resolution with serialized prompt queue
diff.lua       ← vimdiff for file edits (udiff only)
ui.lua         ← modal renderer (getRun detail only)
statusline.lua ← statusline with memoization
hud.lua        ← signs, virtual text, toasts
selection.lua  ← visual selection capture
patch.lua      ← udiff parser/applicator
```

## Server Contract (frozen)

### RPC Methods

**Protocol**: `init { name, projectRoot }`, `ping`, `discover`
**Models**: `getModels`, `addModel`, `removeModel`
**Entries**: `get { path, run, persist?, readonly? }`, `store { path, run?, persist?, ignore?, clear? }`, `getEntries { pattern?, run? }`
**Runs**: `startRun { model }`, `ask { model, prompt, run? }`, `act { model, prompt, run? }`, `run/resolve`, `run/abort`, `run/config`, `run/rename`, `run/inject`, `getRuns`, `getRun`
**Skills**: `skill/add { run, name }`, `skill/remove { run, name }`, `getSkills { run }`, `listSkills`
**Personas**: `persona/set { run, name? }`, `listPersonas`

### Notifications

- `run/progress` — `{ run, turn, status }` — progress strings: thinking, processing, retrying
- `run/state` — `{ run, turn, status, summary, history[], proposed[], telemetry }` — HTTP status codes
- `ui/render` — `{ text, append }`
- `ui/notify` — `{ text, level }`

### Tool types (proposed items)

`set`, `rm`, `mv`, `cp`, `sh`, `env`, `ask_user`

### Status codes

`100` queued, `102` running, `200` completed, `202` proposed, `499` aborted, `500` failed

### Field names

`body` (not value), `attributes` (not meta)

## Prerelease Checklist

### Code quality
- [x] Architecture split: state / transport / dispatch / client
- [x] resolve.lua extracted with prompt queue
- [x] Per-request callbacks (no global callback fields)
- [x] Statusline memoization with dirty flag
- [x] pcall on all callbacks and notification handlers
- [x] Logs to stdpath("log")
- [x] Healthcheck: nvim version, plenary, server connectivity, active run
- [x] No legacy RPC names, field names, or tool types
- [x] No wizard (removed)
- [x] No fallback patterns masking bugs

### Testing
- [x] 13 unit test files, 109+ tests, 0 failures
- [x] Tests use v2 contract shapes (HTTP status codes, body/attributes)
- [x] Crash prevention tests for vim.NIL in all positions
- [x] Structural integrity tests with content assertions
- [ ] E2e passes against live server (blocked on provider stability)
- [ ] Scenario tests updated for v2 contract

### Documentation
- [ ] doc/rummy.txt — update all commands, keymaps, config options
- [ ] README.md — lazy.nvim setup example, feature overview, keybinding table
- [ ] ARCHITECTURE.md — module map, data flow, server contract summary

### Release
- [ ] Remove CLIENT_QUESTIONS.md, CLIENT_ANSWERS.md, g420-improvements.md (dev artifacts)
- [ ] Remove stale e2e test files that reference old contract (live_e2e_spec, scenario_e2e_spec, prefix_control_spec)
- [ ] Clean up test/ root (e2e_lifecycle.lua, rigorous_e2e.lua, visual_*.lua — assess if still valid)
- [ ] Tag v0.2.0

