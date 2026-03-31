#\a Rummy.nvim — Project Scratchpad

## Principles

* Lean Neovim client — all AI logic lives server-side (Rummy service, default port 3044)
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`
* Built in coordination with the Rummy service — expect the server API to evolve
* Robust unit, integration, and e2e testing (no mocking on e2e)
* `demo.sh` for isolated testing outside user's nvim ecosystem
:AI[]

## Progress

### Implemented

- [x] Core interaction: Ask, Act, Run with visual selection, range, modifiers (reset/noContext/fork)
- [x] AI metacommand with prefix shorthands (`?`, `:`, `!`) and `/` subcommand routing
- [x] History modal with markdown rendering, atomic turn replacement, folding
- [x] Run management: rename (server RPC), list/switch (server RPC)
- [x] Context visibility: active, readOnly, ignore, drop (per file/pattern)
- [x] Persona selection from `~/.rummy/personas/*.md`
- [x] Model list caching from INIT and GETMODELS responses
- [x] Model picker (`RummyModel` / `AI/model`) with optional direct name arg
- [x] Model selection creates new run: stored choice consumed on next ask/act as `model` + `reset=true`
- [x] Background process isolation (headless nvim + WebSocket bridge)
- [x] `RummyClear` resets the modal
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
- [x] `RummyStop` / `AI/abort` → aborts pending diffs and stops background process (client-side only)
- [x] `RummyDiscover` / `AI/discover` → fetches and logs server capabilities
- [x] Act response handling: detects `status: "proposed"` with findings count
- [x] Server-owned temperature via `setTemperature`/`getTemperature` RPCs
- [x] Server-owned skills via `getSkills` RPC; `skill/add` sends only `name`
- [x] Server-owned run naming via `run/rename` and `getRuns` RPCs
- [x] Cumulative usage: server sends totals in `turn.usage`, client reads directly (no accumulation)
- [x] BTW feature: `:AI... message` sends `run/inject { run, message }`
- [x] `editor/diff` payloads confirmed: `{ findingId, type, file, patch, error, warning, run }`

### FIXME

- [ ] **FIXME: `patch` format varies by type.** `type: "create"` sends full file content. `type: "edit"` sends SEARCH/REPLACE block (not standard udiff). `diff.lua` currently assumes udiff for everything — needs to handle create (write content directly) and edit (parse SEARCH/REPLACE or udiff) separately.
- [ ] **FIXME: Context commands are fire-and-forget.** No confirmation feedback from server.
- [ ] **FIXME: 2 pre-existing visual_protocol_spec.lua test failures** (Run mode selection capture returns nil).
- [x] ~~**FIXME: Phantom RPCs.**~~ `clear` and `stop` are client-side only — no RPC sent. `RummyClear` deletes the current run's label and resets the modal. `RummyStop` kills the background process.
- [x] ~~**FIXME: Turn fields not rendered.**~~ `errors`, `warnings`, `infos`, `assistant.todo`, `assistant.known`, `assistant.unknown` are rendered inside the PACKETS section of each turn.
- [x] ~~**FIXME: `temperature` param.**~~ Temperature is now server-owned via `setTemperature`/`getTemperature` RPCs.

### Decided Against

- ~~RummyRalph / AI/ralph~~ — removed
- ~~RummyNextTask / AI/next_task~~ — removed
- ~~RummySave / RummyLoad~~ — replaced by server-managed runs
- ~~setModel RPC~~ — model selection creates a new run instead
- ~~RummyTree / RummyFullTree~~ — replaced by RummyTest / RummyTestAuto
- ~~context.lua module~~ — dead code, commands.lua sends RPC directly
- ~~diff/accept, diff/reject RPCs~~ — replaced by `run/resolve` and `run/abort`

### Open Questions

- None currently tracked
