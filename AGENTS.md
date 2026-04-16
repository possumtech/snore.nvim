# Rummy.nvim — Agent Scratchpad

## Principles

* Asynchronous by design — the UI never blocks on server inference
* Fail-fast RPC — background process restarts automatically on connection loss
* Lean Neovim client — all AI logic lives server-side (Rummy service, default port 3044)
* Single source of truth — the server owns runs, state, and naming. The client renders what it's told.
* Polite keybindings — never imposed, only on explicit `apply_default_keymaps()`
* No fallbacks — one contract, everything breaks visibly on mismatch
* Run = Tab — each run is a tab with a waterfall log, input buffer, and transient splits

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
patch.lua      ← udiff parser/applicator
statusline.lua ← statusline provider
hud.lua        ← signs, virtual text, toasts
selection.lua  ← visual selection capture
```

### Planned new modules
```
run_tab.lua    ← tab lifecycle, waterfall buffer, layout management
input.lua      ← input buffer for chat-style interaction
stream.lua     ← streaming sh/env output with server RPC
```

### Modules to remove
```
ui.lua         ← floating modal (replaced by run_tab.lua)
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

## Tab Refactor

Four phases. Each is shippable independently. Earlier phases don't depend on later ones.

### Phase 1: Run Tab (replaces modal)

The run becomes a tab. The waterfall buffer is the primary view.

**Layout (no active diff/stream):**
```
┌─────────────────────────────────────┐
│ waterfall (run log, read-only)      │
├─────────────────────────────────────┤
│ >> _  (input buffer)                │
└─────────────────────────────────────┘
```

**Waterfall buffer:**
- [ ] New `run_tab.lua` — creates tab, manages waterfall + input buffers
- [ ] Append-only scratch buffer (`buftype=nofile`, `modifiable` toggled for writes)
- [ ] Each `run/state` notification appends new history entries to the waterfall
- [ ] Entry format: `[turn] scheme — preview` (one-liner, collapsed)
- [ ] Prompts, updates, summaries expanded inline (multi-line)
- [ ] Everything else collapsed to one line (expand with fold or keymap)
- [ ] Auto-scroll to bottom unless user has scrolled up
- [ ] Tab title shows run alias
- [ ] `q` closes the tab
- [ ] Tab-local variable stores the run alias (not global `current_run`)

**Run lifecycle:**
- [ ] `startRun` opens a new tab
- [ ] `RummyRuns` picker switches to existing tab or opens one
- [ ] `RummyClear` closes the tab
- [ ] `RummyStop` sends abort but keeps the tab (read the final state)
- [ ] Multiple run tabs can coexist — one per run

**Remove:**
- [ ] `ui.lua` — floating modal, `render_run_detail`, `on_run_state`, `toggle`
- [ ] `getRun` polling from `on_run_state` — waterfall renders from notifications directly
- [ ] Fold machinery (`RummyFoldExpr`, box-drawing markers, `zM`/`zv` dance)

### Phase 2: Chat Input

The input buffer at the bottom of the run tab.

- [ ] New `input.lua` — small editable buffer anchored at bottom of run tab
- [ ] `<CR>` in normal mode submits the content as `act` with the tab's run alias
- [ ] `?` prefix → `ask`, `:` prefix → `act`, plain text → `act`
- [ ] `<CR>` in insert mode is newline (multi-line prompts)
- [ ] Submit clears the input buffer — the prompt appears in the waterfall
- [ ] Visual selection from other buffers carries over as context
- [ ] Input buffer reads `run` and `model` from tab-local state, not global
- [ ] `:AI` commands still work from any buffer — input buffer is a convenience, not the only path

### Phase 3: Diff in Run Tab (replaces diff tab)

Diffs open as a middle split within the run tab instead of a new tab.

**Layout (active diff):**
```
┌─────────────────────────────────────┐
│ waterfall                           │
├─────────────────────────────────────┤
│ original │ proposed  (vimdiff)      │
├─────────────────────────────────────┤
│ >> _                                │
└─────────────────────────────────────┘
```

- [ ] `diff.lua` opens splits within the run tab instead of `tabnew`
- [ ] Accept/reject closes the diff split, returns to waterfall + input
- [ ] Multiple pending diffs queue — one at a time in the split
- [ ] Diff keymaps (`\ay`, `\an`, `\ae`) work in the diff split
- [ ] If no run tab exists (command sent from `:AI:`), fall back to current behavior (new tab)

### Phase 4: Stream in Run Tab

Streaming `sh`/`env` output as a split within the run tab.

**Layout (active stream):**
```
┌─────────────────────────────────────┐
│ waterfall                           │
├─────────────────────────────────────┤
│ --- npm test (running) ---          │
│ PASS auth.test.js                   │  stream split (read-only, live)
│ PASS session.test.js                │
├─────────────────────────────────────┤
│ >> _                                │
└─────────────────────────────────────┘
```

- [ ] New `stream.lua` — manages job → buffer → server RPC
- [ ] `vim.fn.jobstart` with `on_stdout`/`on_stderr` callbacks
- [ ] Batched appends (every 10 lines or 100ms) to reduce API calls
- [ ] Stream chunks sent to server via `stream { run, path, channel, chunk }`
- [ ] On job exit: `stream/completed { run, path, exit_code }`
- [ ] Closing the stream split: kills job, sends `stream/aborted`
- [ ] `BufWipeout` autocmd for cleanup
- [ ] User approves the command BEFORE it starts (prompt in resolve queue)
- [ ] Resolve sends `accept`, then stream.lua takes over execution
- [ ] Multiple concurrent streams stack as splits
- [ ] Auto-scroll unless user scrolled up

**Server RPCs:**
- [ ] `stream { run, path, channel, chunk }` — append chunk
- [ ] `stream/completed { run, path, exit_code?, duration? }` — finalize
- [ ] `stream/aborted { run, path, reason?, duration? }` — cancel

### Phase 5: Cleanup

After all four phases ship:

- [ ] Remove `ui.lua` entirely
- [ ] Remove modal highlight groups (`RummyBlock_*`, `RummyRunHeader`)
- [ ] Remove modal keymaps (`q`, `<Esc>` on history buffer)
- [ ] Update `doc/rummy.txt` for tab-based UI
- [ ] Update `README.md` screenshots/descriptions
- [ ] Update tests — replace `render_run_detail` tests with waterfall tests
