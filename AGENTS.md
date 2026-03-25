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
- [x] Context visibility: active, readOnly, ignore, drop (per file/pattern)
- [x] Persona selection from `~/.rummy/personas/*.md`
- [x] Model list caching from INIT and GETMODELS responses
- [x] Model picker (`RummyModel` / `AI/model`) with optional direct name arg
- [x] Model selection creates new run: stored choice consumed on next ask/act as `model` + `reset=true`
- [x] Background process isolation (headless nvim + WebSocket bridge)
- [x] `RummyClear` deletes current run's label from storage
- [x] All AI/ subcommand routes explicitly mapped
- [x] `RummyTest` redesigned: set command with args, run without args, prompt before send
- [x] `RummyTestAuto` added: auto-run + auto-send results
- [x] RPC logging: client.lua → `/tmp/rummy_client.log`, background_client.lua → `/tmp/rummy_background.log`
- [x] `demo.sh` wipes logs on start for clean runs
- [x] `user_prompt` handler works: `vim.ui.input` → sends `run/step/response` back
- [x] `run/progress` handler works: echoes model + status to cmdline
- [x] Finding resolution protocol: `editor/diff` → `diff.push` → vim diff split → `run/resolve`
- [x] `patch.lua`: udiff parser and applicator
- [x] Yolo mode: `RummyYolo` / `AI/yolo` toggles auto-accept
- [x] `RummyAbort` / `AI/abort` → sends `run/abort` to discard all unresolved findings
- [x] `RummyDiscover` / `AI/discover` → fetches and logs server capabilities
- [x] Act response handling: detects `status: "proposed"` with findings count
- [x] `editor/diff` payloads confirmed: `{ findingId, type, file, patch, error, warning, runId }`

### FIXME

- [ ] **FIXME: `patch` format varies by type.** `type: "create"` sends full file content. `type: "edit"` sends SEARCH/REPLACE block (not standard udiff). `diff.lua` currently assumes udiff for everything — needs to handle create (write content directly) and edit (parse SEARCH/REPLACE or udiff) separately.
- [ ] **FIXME: Context commands are fire-and-forget.** No confirmation feedback from server.
- [ ] **FIXME: 2 pre-existing visual_protocol_spec.lua test failures** (Run mode selection capture returns nil).
- [ ] **FIXME: Phantom RPCs.** Plugin sends `clear`, `stop` which aren't in discover.
- [ ] **FIXME: Server methods not implemented.** `startRun`, `systemPrompt`, `skill/add`, `skill/remove` exist but plugin doesn't use them.
- [ ] **FIXME: Turn fields not rendered.** `errors`, `warnings`, `infos`, `assistant.todo`, `assistant.known`, `assistant.unknown` from server turns are silently dropped.
- [ ] **FIXME: `temperature` param.** Server accepts `temperature` on ask/act but plugin never passes it.

### Decided Against

- ~~RummyRalph / AI/ralph~~ — removed
- ~~RummyNextTask / AI/next_task~~ — removed
- ~~RummySave / RummyLoad~~ — replaced by persistent label↔runId table
- ~~setModel RPC~~ — model selection creates a new run instead
- ~~RummyTree / RummyFullTree~~ — replaced by RummyTest / RummyTestAuto
- ~~context.lua module~~ — dead code, commands.lua sends RPC directly
- ~~diff/accept, diff/reject RPCs~~ — replaced by `run/resolve` and `run/abort`

### Open Questions

- Storage pruning: consider reconciliation on init via server's discover endpoint

### A Little Code Poetry

When bugs appear and tests all fail,  
When logic seems beyond the pale,  
Remember this, both firm and true:  
Every master was once like you.

The errors stack, the warnings chime,  
Each one a step in coding time.  
So take a breath, don't lose your cheer -  
The solution's always near!

Keep typing on with joy and grace,  
Each line you write finds its right place.  
For every program, great or small,  
Begins with just one simple call.
