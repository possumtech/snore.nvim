# Rummy.nvim — Project Scratchpad

## Principles

* Lean Neovim client — all AI logic lives server-side (Rummy service, port 3045)
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`
* Built in coordination with the Rummy service — expect the server API to evolve
* Robust unit, integration, and e2e testing (no mocking on e2e)
* `demo.sh` for isolated testing outside user's nvim ecosystem

## Progress

### Implemented

- [x] Core interaction: Ask, Act, Run with visual selection, range, modifiers (reset/noContext/fork)
- [x] AI metacommand with prefix shorthands (`?`, `:`, `!`) and `/` subcommand routing
- [x] History modal with markdown rendering, atomic turn replacement, folding
- [x] Run labeling: name, rename, delete, list/switch, auto-label on first completion
- [x] Label persistence via `stdpath("data")/rummy_labels.json`
- [x] Diff management: accept, reject, next, prev (via notification RPCs)
- [x] Context visibility: active, readOnly, ignore, drop (per file/pattern)
- [x] Persona selection from `~/.rummy/personas/*.md`
- [x] Model list caching from INIT and GETMODELS responses
- [x] Model picker (`RummyModel` / `AI/model`)
- [x] Background process isolation (headless nvim + WebSocket bridge)
- [x] `RummyClear` deletes current run's label from storage
- [x] All AI/ subcommand routes explicitly mapped (clear, stop, accept, reject, next, prev, testAuto)
- [x] `context.lua` dead module removed — commands send `activate`/`readOnly`/`ignore`/`drop` directly
- [x] `RummyNextTask` command and `<leader>aN` keymap removed
- [x] `RummyTest` redesigned: set command with args, run without args, prompt before send
- [x] `RummyTestAuto` added: auto-run + auto-send results (ralph lite)
- [x] `<leader>at` → set/run test, `<leader>aT` → auto-send test results
- [x] Model selection creates new run: `RummyModel [name]` stores choice, next ask/act sends `model` + `reset=true`
- [x] `setModel` RPC removed — model is a property of the run, not a session variable

### In Progress

- [ ] Fix 2 failing `visual_protocol_spec.lua` tests (Run mode selection — pre-existing)

### Decided Against

- ~~RummyRalph / AI/ralph~~ — removed
- ~~RummyNextTask / AI/next_task~~ — removed
- ~~RummySave / RummyLoad~~ — replaced by persistent label↔runId table
- ~~setModel RPC~~ — model selection creates a new run instead
- ~~RummyTree / RummyFullTree~~ — replaced by RummyTest / RummyTestAuto
- ~~context.lua module~~ — dead code, commands.lua sends RPC directly

### Open Questions

- Storage pruning: consider reconciliation on init via server's discover endpoint (tasks → todo migration)
