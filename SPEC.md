# SPEC.md

Technical specification for rummy.nvim internals. For user documentation see `doc/rummy.txt`.

Numbering: `S-{section}.{item}`. Test coverage column references test file and case name.

---

## S-1: Modules

| # | Module | Role |
|---|---|---|
| S-1.1 | `init.lua` | Entry point. Calls `commands.setup()`, `run_tab.setup()`, `stream.setup()`, `statusline.setup_highlights()`, `hud.setup()`. |
| S-1.2 | `config.lua` | Configuration with defaults (`host`, `port`). |
| S-1.3 | `state.lua` | Per-run state buckets. `run_states[alias]` keyed by run alias. Every accessor requires an explicit alias — no global "current run." |
| S-1.4 | `transport.lua` | JSON-RPC send/receive. Spawns headless background nvim, stdin/stdout, request queue. |
| S-1.5 | `dispatch.lua` | Response/notification routing. Writes to per-run state keyed by alias. No global side effects, no buffer association changes. |
| S-1.6 | `client.lua` | Thin facade. Autocmds (VimLeavePre, BufEnter). Config methods require an explicit `run`; refuse otherwise. |
| S-1.7 | `commands.lua` | All commands. `active_run()` = tab alias → `vim.b.rummy_run` → parsed `rummy://input/<alias>`. No global fallback. Commands without a run refuse ("No buffer — open a file first") or prompt via picker. |
| S-1.8 | `run_tab.lua` | Tab-per-run. Waterfall buffer (`buftype=nofile`, `filetype=xml`). Input buffer at bottom. |
| S-1.9 | `input.lua` | 1-line input. `<CR>` submits. `?` → ask, `:` → act, plain → act. |
| S-1.10 | `stream.lua` | Streaming sh/env. Batched 100ms. RPCs: `stream`, `stream/completed`, `stream/aborted`. |
| S-1.11 | `resolve.lua` | Serialized prompt queue. Routes: set→diff, rm→delete, mv/cp→move, env/sh→stream, ask_user→prompt. |
| S-1.12 | `diff.lua` | Vimdiff splits within run tab. Accept/reject/edit. Yolo auto-applies. |
| S-1.13 | `patch.lua` | Unified diff parser/applicator. |
| S-1.14 | `statusline.lua` | Per-buffer statusline. Reads THIS buffer's run via tab → `vim.b.rummy_run` → parsed `rummy://input/<alias>`. No run = only the file-visibility badge (if any). |
| S-1.15 | `hud.lua` | Signs, virtual text, toasts. Per-buffer visibility. |
| S-1.16 | `selection.lua` | Visual selection → `<selection>` XML envelope. |
| S-1.17 | `keymaps.lua` | Polite defaults under `<leader>a`. |
| S-1.18 | `health.lua` | `:checkhealth rummy`. |
| S-1.19 | `background_client.lua` | Headless nvim WebSocket bridge. |

---

## S-2: Run Resolution

Strict buffer-per-run: every AI action originates from a buffer and
that buffer's run association is the only authoritative source. There
is no global "current run" singleton. Three legitimate contexts:
tab membership, buffer-local `vim.b.rummy_run`, or a synthetic input
buffer named `rummy://input/<alias>`. Anything else refuses.

| # | Behavior | Test |
|---|---|---|
| S-2.1 | `active_run()` returns run-tab alias when on a tab | `command_sanity: RummyRename sends mv on run:// entries for this buffer's run` |
| S-2.2 | `active_run()` reads `vim.b.rummy_run` on source buffers | `command_sanity: vim.b.rummy_run is the authoritative source for active_run` |
| S-2.3 | `active_run()` parses `rummy://input/<alias>` on input buffers | — |
| S-2.4 | `active_run()` returns nil with no other fallback | — |
| S-2.5 | `resolve_run_then()` refuses "No buffer" when not on a real, editable buffer | — |
| S-2.6 | `resolve_run_then()` shows picker on a real buffer without a run | — |
| S-2.7 | `capture_alias_if_new()` binds server-synthesized alias to `vim.b[origin].rummy_run` on response | — |
| S-2.8 | `:RummyAskNew` / `::` / `??` force anonymous `set run://` regardless of buffer association | `command_sanity: RummyAskNew creates new run then sends set mode=ask` |
| S-2.9 | Rename retargets every buffer with the old alias | `live_e2e: run/rename works` |

---

## S-3: Per-Run State

Pure container. Every accessor takes an explicit alias or returns nil
(or zero for tokens). No fallbacks to any global.

| # | Behavior | Test |
|---|---|---|
| S-3.1 | `run_states[alias]` created on first access via `ensure_run` | `dispatch: telemetry tokens are set directly` |
| S-3.2 | Getters require explicit alias; nil alias → nil result | — |
| S-3.3 | `rename_run()` migrates the state bucket from old to new alias | `live_e2e: run/rename works` |
| S-3.4 | Two runs maintain independent state — no shared "current" | `dispatch: two runs don't clobber each other` |
| S-3.5 | `run/state` notifications update only the specified alias's bucket | `dispatch: updates state keyed by alias only — no global side effects` |
| S-3.6 | `run/progress` notifications update only the specified alias's bucket | `dispatch: progress updates are keyed by alias — no buffer association` |
| S-3.7 | Notifications never mutate buffer associations | `dispatch: updates state keyed by alias only — no global side effects` |

---

## S-4: RPC Protocol

### S-4.1: Transport

| # | Behavior | Test |
|---|---|---|
| S-4.1.1 | Normalization: `vim.NIL` → nil recursively | `dispatch: all-null optional fields do not crash` |
| S-4.1.2 | Normalization: `\r` stripped from strings | — |
| S-4.1.3 | Error isolation: pcall wraps dispatch handlers | `dispatch: unknown method is silently ignored` |
| S-4.1.4 | Background process exit resets state | `e2e_offline: silently resets state when background process exits` |
| S-4.1.5 | Reconnects after connection drop | `live_e2e: reconnects after connection drop` |

### S-4.2: Client → Server Methods (Protocol 2.0.0)

See `PLUGINS.md` §11 in the rummy server repo for the authoritative
wire contract. This table enumerates what the nvim client sends.

**Primitives** (SPEC §0.2). Object-args. Writer is `client` server-side.

| # | Method | Test |
|---|---|---|
| S-4.2.1 | `rummy/hello { name, projectRoot, clientVersion }` | `rummy: can setup without errors` |
| S-4.2.2 | `set { run?, path, body?, state?, fidelity?, outcome?, attributes?, append?, pattern?, bodyFilter? }` | `command_sanity: RummyAsk sends set mode=ask with prompt in body` |
| S-4.2.3 | `get { run, path, bodyFilter?, fidelity? }` | — |
| S-4.2.4 | `rm { run, path, bodyFilter? }` | — |
| S-4.2.5 | `cp { run, from, to, fidelity? }` | — |
| S-4.2.6 | `mv { run, from, to, fidelity? }` | `command_sanity: RummyRename sends mv on run:// entries for this buffer's run` |
| S-4.2.7 | `update { run, body, status?, attributes? }` | — |

**Run lifecycle via primitives** (SPEC §11.4). Every run-scoped action
is a `set` on a `run://<alias>` path.

| # | Action | Mapping |
|---|---|---|
| S-4.2.8 | Start named run | `set { path: "run://<alias>", body: <prompt>, attributes: { model, mode, ... } }` |
| S-4.2.9 | Start anonymous run | `set { path: "run://", body: <prompt>, attributes: { model, mode, ... } }` — server synthesizes `${model}_${epoch}` and returns `{ ok, alias }` |
| S-4.2.10 | Cancel run | `set { path: "run://<alias>", state: "cancelled" }` |
| S-4.2.11 | Inject continuation | `set { path: "run://<alias>", body: <message> }` |
| S-4.2.12 | Hot-swap config | `set { path: "run://<alias>", attributes: { model?, temperature?, contextLimit?, persona? } }` |
| S-4.2.13 | Rename run | `mv { run, from: "run://<old>", to: "run://<new>" }` |
| S-4.2.14 | Resolve proposal | `set { run, path: "<entry>", state: "resolved", body?: <output> }` |
| S-4.2.15 | Reject proposal | `set { run, path: "<entry>", state: "cancelled" }` |

**Config & queries** (§11.5 typed helpers).

| # | Method | Test |
|---|---|---|
| S-4.2.16 | `ping` | `command_sanity: RummyPing sends ping` |
| S-4.2.17 | `discover` | `command_sanity: RummyDiscover sends discover` |
| S-4.2.18 | `getModels` | `model_selection: sends getModels when cache is empty` |
| S-4.2.19 | `getRuns` | `live_e2e: getRuns returns run list` |
| S-4.2.20 | `getRun { run }` | — |
| S-4.2.21 | `getEntries { run?, pattern?, scheme?, state?, fidelity?, bodyFilter? }` | `command_sanity: RummyFiles sends getEntries` |
| S-4.2.22 | `file/constraint { pattern, visibility }` (project-scoped; no run) | `command_sanity: RummyActive sends file/constraint visibility=active` |
| S-4.2.23 | `file/drop { pattern }` (project-scoped; no run) | `command_sanity: RummyDrop sends file/drop` |
| S-4.2.24 | `getConstraints` (project-scoped) | — |
| S-4.2.25 | `getSkills { run }` / `listSkills` / `skill/add` / `skill/remove` | — |
| S-4.2.26 | `listPersonas` / `persona/set { run, name? }` | — |
| S-4.2.27 | `stream { run, path, channel, chunk }` / `stream/completed` / `stream/aborted` | — |

### S-4.3: Server → Client Notifications

| # | Method | Test |
|---|---|---|
| S-4.3.1 | `run/state` sets per-run telemetry | `dispatch: telemetry tokens are set directly`, `dispatch: cost from telemetry sets cost directly` |
| S-4.3.2 | `run/state` summary sets status text | `dispatch: summary sets run_status_text` |
| S-4.3.3 | `run/state` appends history to waterfall | `full_chain: run/state notification appends to waterfall` |
| S-4.3.4 | `run/state` terminal status closes document | `ui_integrity: close_document appends closing tags` |
| S-4.3.5 | `run/progress` updates status and turn | `dispatch: thinking status updates run_status`, `dispatch: turn sequence tracked from progress` |
| S-4.3.6 | `run/proposal` routes to resolve.process | `dispatch: run/proposal with ask_user triggers vim.ui.select` |
| S-4.3.7 | `run/proposal` parses JSON string attributes | `dispatch: run/proposal parses JSON string attributes` |
| S-4.3.8 | `ui/notify` shows vim.notify | — |
| S-4.3.9 | Terminal status (≥200) does not get overwritten by mid-turn (<200) | `dispatch: terminal status (>=200) not overwritten by mid-turn status` |

### S-4.4: Run status codes (numeric)

Carried on the `run/state` wire as `status`. The nvim client treats
these as integers; the rummy server dual-tracks a string `state` on
`run://` entries (SPEC §0.5) but the wire here remains numeric:
`100` queued, `102` running, `200` completed, `202` proposed, `499`
cancelled, `500` failed.

### S-4.5: Entry state vocabulary (string)

Proposal resolutions and `run://` state transitions use the entry
state enum: `proposed | streaming | resolved | failed | cancelled`.

### S-4.6: Field Names

`body` (not value), `attributes` (not meta). Tool type derived from
path scheme (`set://` → `set`).

---

## S-5: Proposal Resolution

| # | Behavior | Test |
|---|---|---|
| S-5.1 | `set` proposals open vimdiff | `dispatch: run/proposal with set queues diff finding` |
| S-5.2 | `rm` proposals prompt for delete | — |
| S-5.3 | `mv`/`cp` proposals prompt for move/copy | — |
| S-5.4 | `sh`/`env` proposals show Run & Send / Run & Discard / Reject | `dispatch: run/proposal with env triggers command execution` |
| S-5.5 | `ask_user` proposals show select or input | `dispatch: run/proposal with ask_user triggers vim.ui.select` |
| S-5.6 | Null patch auto-rejects | `dispatch: run/proposal with null patch auto-rejects`, `command_sanity: auto-rejects findings with null patch` |
| S-5.7 | Prompt queue serializes — one prompt at a time | — |
| S-5.8 | Yolo mode auto-accepts set/rm/mv/cp/sh/env | `scenario_e2e: S2 act produces proposed edit, yolo auto-accepts` |
| S-5.9 | Resolution sends `{ run, resolution: { path, action } }` | `dispatch: run/proposal with null patch auto-rejects` |
| S-5.10 | File path extracted from `meta.file or meta.target or scheme URL` | `dispatch: file path extracted from scheme URL when meta.file missing` |
| S-5.11 | Directory write guard prevents writing to directories | `command_sanity: directory write guard prevents writing to directories` |

---

## S-6: Waterfall Buffer

| # | Behavior | Test |
|---|---|---|
| S-6.1 | Run tab creates waterfall buffer (buftype=nofile, filetype=xml) | `ui_integrity: opens a run tab with a waterfall buffer` |
| S-6.2 | History entries appended as XML | `ui_integrity: appends history entries to the waterfall` |
| S-6.3 | Entries deduplicated by path | `ui_integrity: deduplicates history entries` |
| S-6.4 | Incremental notifications build cumulative waterfall | `ui_integrity: incremental notifications build complete waterfall` |
| S-6.5 | Hidden schemes: user, assistant, instructions, progress, known, unknown | `ui_integrity: hidden schemes are not rendered` |
| S-6.6 | Blacklisted attributes: merge, patch | `ui_integrity: blacklisted attributes are stripped` |
| S-6.7 | Auto-scroll to bottom unless user scrolled up | — |
| S-6.8 | Fold: prompt/update expanded, everything else folded | — |
| S-6.9 | `<run>` tag refreshed with telemetry on append | — |
| S-6.10 | Terminal status appends `</turn></run>` | `ui_integrity: close_document appends closing tags` |
| S-6.11 | Switching to existing tab does not create duplicate | `ui_integrity: switching to existing tab does not create a new one` |
| S-6.12 | Run tag shows tokens and cost from per-run state | — |

---

## S-7: Commands

| # | Command | Test |
|---|---|---|
| S-7.1 | `RummyAsk` sends ask | `command_sanity: RummyAsk sends ask with prompt` |
| S-7.2 | `RummyAct` sends act | `command_sanity: RummyAct sends act with prompt` |
| S-7.3 | `RummyAskNew` creates run then asks | `command_sanity: RummyAskNew creates new run then sends ask` |
| S-7.4 | `RummyActNew` creates run then acts | `command_sanity: RummyActNew creates new run then sends act` |
| S-7.5 | `RummyAskDumb` sends noRepo | `command_sanity: RummyAskDumb sends ask with noRepo` |
| S-7.6 | `RummyActDumb` sends noRepo | `command_sanity: RummyActDumb sends act with noRepo` |
| S-7.7 | `RummyAskFork` sends fork | `command_sanity: RummyAskFork sends ask with fork` |
| S-7.8 | `RummyActFork` sends fork | `command_sanity: RummyActFork sends act with fork` |
| S-7.9 | `RummyFork` sends fork | `command_sanity: RummyFork sends act with fork` |
| S-7.10 | `RummyAsk!` / `RummyAct!` bang sends noRepo | `command_sanity: RummyAsk! sends ask with noRepo via bang` |
| S-7.11 | `RummyRun` executes command, sends output as act | `command_sanity: RummyRun executes command and sends act` |
| S-7.12 | `RummyRuns` picker opens/creates tab, stamps buffer | — |
| S-7.13 | `RummyRename` sends `mv` on `run://` entries, retargets buffer associations, rejects invalid names | `command_sanity: RummyRename rejects invalid names`, `command_sanity: RummyRename sends mv on run:// entries for this buffer's run` |
| S-7.14 | `RummyStop` cancels this buffer's run, aborts diffs/streams | `command_sanity: RummyStop aborts pending diffs and stops` |
| S-7.15 | `RummyClear` cancels and closes tab for this buffer's run, detaches association | `command_sanity: RummyClear resolves run and resets session` |
| S-7.16 | `RummyModel` picker or direct select (hot-swaps on existing run; queues model pick otherwise) | `command_sanity: RummyModel picker uses display field and hot-swaps on existing run`, `model_selection: sends getModels when cache is empty` |
| S-7.17 | `RummyPersona` picker sends `persona/set` | — |
| S-7.18 | `RummySkill` toggle +name/-name or picker | — |
| S-7.19 | `RummyActive` sends `file/constraint { visibility: "active" }` (project-scoped) | `command_sanity: RummyActive sends file/constraint visibility=active` |
| S-7.20 | `RummyReadOnly` sends `file/constraint { visibility: "readonly" }` (server-enforced) | `command_sanity: RummyReadOnly sends file/constraint visibility=readonly` |
| S-7.21 | `RummyIgnore` sends `file/constraint { visibility: "ignore" }` | `command_sanity: RummyIgnore sends file/constraint visibility=ignore` |
| S-7.22 | `RummyDrop` sends `file/drop` to remove overlay row | `command_sanity: RummyDrop sends file/drop` |
| S-7.23 | `RummyFiles` sends `getEntries { run, scheme: "file", pattern: "*" }` | `command_sanity: RummyFiles sends getEntries` |
| S-7.24 | `RummyStatus` sends `getEntries { run, scheme: "file", pattern: <rel> }` | `command_sanity: RummyStatus sends getEntries with run, pattern, scheme` |
| S-7.25 | `RummyTest` set/run test command | `command_sanity: RummyTest with args sets command`, `command_sanity: RummyTest without args runs saved command` |
| S-7.26 | `RummyTestAuto` auto-sends | `command_sanity: RummyTestAuto runs and auto-sends without prompt` |
| S-7.27 | `RummyYolo` toggles yolo | `command_sanity: RummyYolo toggles yolo mode` |
| S-7.28 | `RummyAccept/Reject/Next/Prev` diff navigation | `command_sanity: RummyAccept does not crash with no pending` (and 3 more) |
| S-7.29 | `RummyToggle` toggles between run tab and previous | `command_sanity: RummyToggle does not crash` |
| S-7.30 | `RummyPing` sends ping | `command_sanity: RummyPing sends ping` |
| S-7.31 | `RummyDiscover` sends discover | `command_sanity: RummyDiscover sends discover` |
| S-7.32 | `RummyTempUp/Down` adjusts temperature | — |
| S-7.33 | `RummyContextUp/Down` adjusts context | — |

---

## S-8: AI Metacommand

| # | Syntax | Routes to | Test |
|---|---|---|---|
| S-8.1 | `:AI` (no args) | Toggle run tab | `command_sanity: AI with no args toggles modal` |
| S-8.2 | `:AI [text]` | Ask (default) | `command_sanity: AI with text defaults to ask` |
| S-8.3 | `:AI? [p]` | Ask | `command_sanity: AI ? routes to ask` |
| S-8.4 | `:AI: [p]` | Act | `command_sanity: AI : routes to act` |
| S-8.5 | `:AI?? [p]` | Ask + new run (ignores buffer's run, forces anonymous start) | `command_sanity: AI ?? routes to ask with new run` |
| S-8.6 | `:AI:: [p]` | Act + new run | `command_sanity: AI :: routes to act with new run` |
| S-8.7 | `:AI??? [p]` | Ask + noRepo | `command_sanity: AI ??? routes to ask with noRepo` |
| S-8.8 | `:AI???? [p]` | Ask + fork | `command_sanity: AI ???? routes to ask with fork` |
| S-8.9 | `:AI... [msg]` | Inject via body-only `set` on this buffer's run | `command_sanity: AI ... injects message via body-only set on this buffer's run`, `command_sanity: AI ... warns when this buffer has no run` |
| S-8.10 | `:AI/[sub]` | Subcommand router | `command_sanity: AI /ping routes to RummyPing`, `command_sanity: AI /clear routes to RummyClear`, `command_sanity: AI /stop routes to RummyStop` |

---

## S-9: Keymaps

| # | Behavior | Test |
|---|---|---|
| S-9.1 | All under `<leader>a`, polite (never overwrite) | `rummy: registers polite keymaps on explicit call` |
| S-9.2 | `<leader>am` maps to RummyModel | `model_selection: maps <leader>am to RummyModel` |
| S-9.3 | `<leader>aR` pre-fills rename with this buffer's run (empty if none) | — |

---

## S-10: Visual Selection

| # | Behavior | Test |
|---|---|---|
| S-10.1 | Characterwise capture with coordinates | `selection: captures characterwise selection (v)` |
| S-10.2 | Linewise capture | `selection: captures linewise selection (V)` |
| S-10.3 | Blockwise capture | `selection: captures blockwise selection (<C-V>)` |
| S-10.4 | Modified buffer omits coordinates | `selection: omits row/col if buffer is modified` |

---

## S-11: Patch

| # | Behavior | Test |
|---|---|---|
| S-11.1 | Parses single hunk | `patch: parses a single hunk` |
| S-11.2 | Parses multiple hunks | `patch: parses multiple hunks` |
| S-11.3 | Applies replacement | `patch: applies a simple replacement` |
| S-11.4 | Applies addition | `patch: applies an addition` |
| S-11.5 | Error on context mismatch | `patch: returns error on context mismatch` |
| S-11.6 | Error on empty patch | `patch: returns error on empty patch` |
| S-11.7 | End-to-end apply_patch | `patch: apply_patch convenience works end to end` |

---

## S-12: Model Selection

| # | Behavior | Test |
|---|---|---|
| S-12.1 | Available models cached from getModels | `model_selection: exposes available_models via accessor` |
| S-12.2 | RummyModel command registered | `model_selection: registers RummyModel command` |
| S-12.3 | Old RummyModels not registered | `model_selection: does not register the old RummyModels command` |
| S-12.4 | AI/model routes to RummyModel | `model_selection: routes AI/model to RummyModel without error` |
| S-12.5 | Fetches models when cache empty | `model_selection: sends getModels when cache is empty` |
| S-12.6 | Hot-swap on existing run via body-less `set run://<alias>` with `attributes.model` | `command_sanity: RummyModel picker uses display field and hot-swaps on existing run` |
| S-12.7 | Anonymous new run via `set run://` on reset/force_new; server synthesizes alias | `command_sanity: RummyAskNew creates new run then sends set mode=ask` |

---

## S-13: Plugin Setup

| # | Behavior | Test |
|---|---|---|
| S-13.1 | Module can be required | `rummy: can be required` |
| S-13.2 | Setup runs without error | `rummy: can setup without errors` |
| S-13.3 | Commands registered after setup | `rummy: registers user commands` |
| S-13.4 | AI? shorthand works | `rummy: executes AI? shorthand` |
| S-13.5 | AI/ subcommand works | `rummy: handles subcommands via AI/ shorthand` |
| S-13.6 | Nil stderr handled | `rummy: handles nil stderr lines gracefully` |

---

## S-14: Live E2E

| # | Behavior | Test |
|---|---|---|
| S-14.1 | Ask completes with tokens | `live_e2e: ask: simple question completes with tokens` |
| S-14.2 | noRepo mode works | `live_e2e: ask: noRepo mode works` |
| S-14.3 | Model display from server | `live_e2e: model display updates from server` |
| S-14.4 | Waterfall renders history | `live_e2e: waterfall renders run history` |
| S-14.5 | BufEnter sends `getConstraints` for HUD overlay | `live_e2e: BufEnter sends getEntries without crash` |
| S-14.6 | Reconnect after drop | `live_e2e: reconnects after connection drop` |
| S-14.7 | Inject via `set { path: "run://<alias>", body }` works against this buffer's run | `live_e2e: run/inject works on this buffer's run` |
| S-14.8 | getRuns works | `live_e2e: getRuns returns run list` |
| S-14.9 | run/rename works | `live_e2e: run/rename works` |

---

## S-15: Scenarios

| # | Scenario | Test |
|---|---|---|
| S-15.1 | Ask returns summary and telemetry | `scenario_e2e: S1` |
| S-15.2 | Act + yolo auto-accepts | `scenario_e2e: S2` |
| S-15.3 | Rejected edit sends reject | `scenario_e2e: S3` |
| S-15.4 | Null patch auto-rejects | `scenario_e2e: S4` |
| S-15.5 | Second ask continues same run | `scenario_e2e: S5` |
| S-15.6 | Yolo accepts without prompting | `scenario_e2e: S6` |
| S-15.7 | run/rename works | `scenario_e2e: S7` |

---

## Coverage Gaps

Remaining items with no test coverage (`—` in test column):

| # | Gap | Priority | Notes |
|---|---|---|---|
| S-2.3 | Input buffer name parse returns alias | LOW | Trivial pattern match; covered indirectly by input.submit behavior |
| S-2.5 | `resolve_run_then` "No buffer" refusal path | MEDIUM | Needs a harness that leaves the test in a no-name scratch buffer |
| S-2.6 | `resolve_run_then` picker flow on real buffer | MEDIUM | Requires mocking async getRuns callback chain |
| S-2.7 | `capture_alias_if_new` buffer binding | MEDIUM | Requires an in-memory "send" that yields a response with alias |
| S-2.9 | Rename retargets every buffer with the old alias | MEDIUM | Requires multiple buffer setup |
| S-5.7 | Prompt queue serialization | LOW | Requires concurrent prompt simulation |
| S-6.7 | Auto-scroll to bottom | LOW | Window scroll state hard to test headless |
| S-6.9 | `<run>` tag refresh on append | LOW | Cosmetic |
| S-6.12 | Run tag shows per-run telemetry | LOW | Cosmetic |
| S-7.32 | Temperature commands | LOW | Requires mocking getRun callback |
| S-7.33 | Context commands | LOW | Requires state.get_context_effective to be set |

Items covered by newly added tests:
- S-2.2: `command_sanity: vim.b.rummy_run is the authoritative source for active_run`
- S-4.3.7: `dispatch: run/proposal parses JSON string attributes`
- S-4.3.9: `dispatch: terminal status (>=200) not overwritten by mid-turn status`
- S-5.10: `dispatch: file path extracted from scheme URL when meta.file missing`
- S-5.11: `command_sanity: directory write guard prevents writing to directories`
- S-6.5: `ui_integrity: hidden schemes are not rendered`
- S-6.6: `ui_integrity: blacklisted attributes are stripped`
- S-6.10: `ui_integrity: close_document appends closing tags`
