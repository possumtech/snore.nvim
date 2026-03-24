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

### In Progress

- [ ] Model selection redesign: `preferred_model` client state → new run on next ask/act (remove `setModel` RPC)
- [ ] `RummyModel` with optional arg for direct selection (`AI/model sonnet`)
- [ ] Reconcile context.lua dead module vs commands.lua direct RPC sends
- [ ] `RummyClear` should clean up label for current run from storage
- [ ] Add missing routes to AI/ explicit mapping (clear, stop, accept, reject, next, prev)
- [ ] Remove `RummyNextTask` command and `<leader>aN` keymap
- [ ] Remove dead keymaps: `<leader>at` (tree), `<leader>aT` (full tree) — or implement them
- [ ] Fix 2 failing `visual_protocol_spec.lua` tests (Run mode selection — pre-existing)

### Decided Against

- ~~RummyRalph / AI/ralph~~ — removed
- ~~RummyNextTask / AI/next_task~~ — removed
- ~~RummySave / RummyLoad~~ — replaced by persistent label↔runId table
- ~~setModel RPC~~ — model selection creates a new run instead

### Open Questions

- Context tree commands (`RummyTree`, `RummyFullTree`): implement or cut? `context.lua` has `tree()`/`full_tree()` functions but they're never wired to commands.
- `context.lua` uses `context/add` + `context/tree` RPC methods. `commands.lua` sends `activate`/`readOnly`/`ignore`/`drop`. Which is the actual server API?
- Should `RummyClear` remove the current run's label, or keep labels as persistent history even after session reset?
- Storage pruning: how to handle orphaned labels when server loses runs?
