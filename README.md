# rummy.nvim

> AI-driven code synthesis and agent orchestration for Neovim

## Features

- **Three interaction modes** -- Ask (`?`), Act (`:`), Run (`!`) -- with visual selection support
- **Full vimdiff integration** -- scratch buffers, `do`/`dp`, selective hunk acceptance
- **Multi-run session management** -- server-managed runs with fork support
- **Configurable personas and toggleable skills** from markdown files
- **Real-time statusline** -- persona, tokens, cost, turn status, yolo indicator
- **Box-drawing fold markers** that never collide with content markdown
- **Smart finding resolution** -- diffs, env commands, run commands, user prompts
- **Server-owned temperature** via RPC, yolo mode for auto-accepting changes

## Requirements

- Neovim >= 0.10
- [plenary.nvim](https://github.com/nvim-lua/plenary.nvim)
- A running Rummy server (default port 3044)
- Nerd Font (recommended, for statusline icons)

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "username/rummy.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  config = function()
    require("rummy").setup({
      -- All options are optional with sensible defaults.
      -- host = "127.0.0.1",
      -- port = 3044,
      -- log_path = "/tmp/rummy_client.log",
      -- background_log_path = "/tmp/rummy_background.log",
      -- persona_dir = "~/.rummy/personas",
      -- skill_dir = "~/.rummy/skills",
    })

    -- Keymaps are polite by default -- only applied on explicit call.
    require("rummy").apply_default_keymaps()
  end,
}
```

## Quick Start

```lua
-- 1. Add to your plugin manager (see Installation above)
-- 2. Start the Rummy server on port 3044
-- 3. Open Neovim and ask a question:
--      :AI? What does this function do?
-- 4. Request a code change:
--      :AI: Fix the null check in parse()
-- 5. Toggle the history modal:
--      <leader>aa
```

## Usage

### Ask Mode -- Inquiry

Ask the model a question without proposing code changes.

```
:AI? What does this function do?
```

Or use `<leader>a?` in normal mode to open the command line pre-filled. In visual mode, `<leader>a?` sends the selected text as context.

### Act Mode -- Code Changes

Request edits. The model proposes changes via unified diffs.

```
:AI: Fix the null check in parse()
```

When the model responds, a vimdiff tab opens for each proposed file. Review and accept or reject each change individually.

### Run Mode -- Execute & Analyze

Run a shell command locally, capture its output, and send it to the model for analysis.

```
:AI! make test
```

### BTW (Run Injection)

Inject a message into the current run without starting a new turn:

```
:AI... check the test output again
```

This sends `run/inject` to the server with the message text.

### Prefix Modifiers

Double the prefix for a new session, triple for no context, quadruple to fork:

| Modifier | Ask | Act | Run |
|---|---|---|---|
| Standard | `:AI?` | `:AI:` | `:AI!` |
| New session | `:AI??` | `:AI::` | `:AI!!` |
| No context | `:AI???` | `:AI:::` | `:AI!!!` |
| Fork | `:AI????` | `:AI::::` | `:AI!!!!` |

### Diff Resolution

When the model proposes changes:

- A dedicated tab opens: left = disk content, right = proposed edit
- Standard vimdiff workflow: `do`, `dp`, `]c`, `[c`
- `<leader>ay` to accept the current diff, `<leader>an` to reject
- `<leader>a]` / `<leader>a[` to jump between diffs
- Yolo mode (`<leader>aY`): auto-accept all diffs and commands without prompting

### Session Management

- Run naming is server-managed
- `<leader>ar` to list and switch between runs (queries server)
- `<leader>aR` to rename the current run (sends to server)
- `<leader>aX` to clear the current session

## Commands

### Interaction

| Command | Shorthand | nargs | range | bang | Description |
|---|---|---|---|---|---|
| `RummyToggle` | `:AI` | 0 | -- | -- | Toggle history modal |
| `RummyAsk` | `:AI?` | `*` | yes | noContext | Ask mode -- inquiry |
| `RummyAct` | `:AI:` | `*` | yes | noContext | Act mode -- surgical edits |
| `RummyRun` | `:AI!` | `*` | yes | -- | Run mode -- execute, capture, send |
| `RummyAskNew` | `:AI??` | `*` | yes | -- | Ask with new session |
| `RummyActNew` | `:AI::` | `*` | yes | -- | Act with new session |
| `RummyAskDumb` | `:AI???` | `*` | yes | -- | Ask with no context |
| `RummyActDumb` | `:AI:::` | `*` | yes | -- | Act with no context |
| `RummyFork` | `:AI::::` | `*` | yes | -- | Act with fork |
| `RummyAskFork` | `:AI????` | `*` | yes | -- | Ask with fork |
| `RummyActFork` | -- | `*` | yes | -- | Act with fork |

### Session

| Command | Shorthand | nargs | Description |
|---|---|---|---|
| `RummyClear` | `:AI/clear` | 0 | Clear current session |
| `RummyStop` | `:AI/stop` | 0 | Stop current generation |
| `RummyModel` | `:AI/model` | `?` | Select model (picker or direct) |
| `RummyPersona` | `:AI/persona` | 0 | Pick persona from markdown files |

### Run Management

| Command | Shorthand | nargs | Description |
|---|---|---|---|
| `RummyRuns` | `:AI/runs` | 0 | Query server for runs, list and switch |
| `RummyRename` | `:AI/rename` | 1 | Rename current run: `:RummyRename <name>` (sends `run/rename` to server) |

### Temperature

| Command | Shorthand | Description |
|---|---|---|
| `RummyTempUp` | -- | Increase temperature by 0.1 (sends `setTemperature` RPC) |
| `RummyTempDown` | -- | Decrease temperature by 0.1 (sends `setTemperature` RPC) |

### Context

| Command | Shorthand | nargs | Description |
|---|---|---|---|
| `RummyActive` | `:AI/active` | `?` | Set file/pattern to active visibility |
| `RummyReadOnly` | `:AI/readOnly` | `?` | Set file/pattern to read-only visibility |
| `RummyIgnore` | `:AI/ignore` | `?` | Set file/pattern to ignored |
| `RummyDrop` | `:AI/drop` | `?` | Demote file/pattern to mappable |
| `RummyFiles` | `:AI/files` | 0 | Request full project file tree |
| `RummyStatus` | `:AI/status` | `?` | Query visibility status of a file |

### Diff

| Command | Shorthand | Description |
|---|---|---|
| `RummyAccept` | `:AI/accept` | Accept pending diff |
| `RummyReject` | `:AI/reject` | Reject pending diff |
| `RummyNext` | `:AI/next` | Jump to next diff |
| `RummyPrev` | `:AI/prev` | Jump to previous diff |

### Test

| Command | Shorthand | nargs | Description |
|---|---|---|---|
| `RummyTest` | `:AI/test` | `?` | With args: set test command. Without: run saved command. |
| `RummyTestAuto` | `:AI/testAuto` | 0 | Run saved test and auto-send results to model |

### Skills

| Command | Shorthand | nargs | Description |
|---|---|---|---|
| `RummySkill` | `:AI/skill` | `?` | Toggle skills. `+name`/`-name` or picker. |

### Mode

| Command | Shorthand | Description |
|---|---|---|
| `RummyYolo` | `:AI/yolo` | Toggle yolo (auto-accept) mode |

### Meta

| Command | Shorthand | Description |
|---|---|---|
| `RummyInit` | `:AI/init` | Initialize project connection |
| `RummyPing` | `:AI/ping` | Ping the server |
| `RummyStop` | `:AI/abort` | Abort pending diffs and stop background process |
| `RummyDiscover` | `:AI/discover` | Request server capabilities |

## Keybindings

All keymaps are polite -- only applied via `require("rummy").apply_default_keymaps()`. Existing mappings are never overwritten. All bindings have descriptive labels, so [which-key.nvim](https://github.com/folke/which-key.nvim) will surface the full `<leader>a` tree automatically.

### Interaction

| Mode | Key | Action |
|---|---|---|
| n | `<leader>aa` | Toggle modal |
| n | `<leader>a?` | Ask mode (opens command line) |
| n | `<leader>a:` | Act mode (opens command line) |
| n | `<leader>a!` | Run mode (opens command line) |
| v | `<leader>a?` | Ask with visual selection |
| v | `<leader>a:` | Act with visual selection |
| v | `<leader>a!` | Run with visual selection |

### Modifiers

| Mode | Key | Action |
|---|---|---|
| n | `<leader>af` | Fork run (opens command line) |
| n | `<leader>aN` | New session (opens command line) |
| n | `<leader>ad` | Dumb/no context (opens command line) |
| n | `<leader>ab` | BTW inject message into run |

### Session

| Mode | Key | Action |
|---|---|---|
| n | `<leader>aX` | Clear session |
| n | `<leader>ax` | Stop generation |
| n | `<leader>ap` | Select persona |
| n | `<leader>am` | Select model |

### Run Management

| Mode | Key | Action |
|---|---|---|
| n | `<leader>ar` | Switch run |
| n | `<leader>aR` | Rename run |
| n | `<leader>as` | Toggle skills |
| n | `<leader>aY` | Toggle yolo mode |

### Temperature

| Mode | Key | Action |
|---|---|---|
| n | `<leader>a<Up>` | Temperature up (+0.1) |
| n | `<leader>a<Down>` | Temperature down (-0.1) |

### Context

| Mode | Key | Action |
|---|---|---|
| n | `<leader>aA` | Set file to active |
| n | `<leader>aI` | Set file to ignored |
| n | `<leader>aO` | Set file to read-only |
| n | `<leader>aD` | Drop file from context |

### Diff

| Mode | Key | Action |
|---|---|---|
| n | `<leader>ay` | Accept proposal |
| n | `<leader>ae` | Accept my edits |
| n | `<leader>an` | Reject change |
| n | `<leader>a]` | Next diff |
| n | `<leader>a[` | Previous diff |

### Info

| Mode | Key | Action |
|---|---|---|
| n | `<leader>aF` | List project files |
| n | `<leader>aS` | File status |

### Test

| Mode | Key | Action |
|---|---|---|
| n | `<leader>at` | Set/run test command (opens command line) |
| n | `<leader>aT` | Auto-send test results |

## Configuration

```lua
require("rummy").setup({
  host = "127.0.0.1",                              -- Rummy server host
  port = 3044,                                      -- Rummy server port
  log_path = "/tmp/rummy_client.log",               -- Client log file
  background_log_path = "/tmp/rummy_background.log", -- Background process log
  persona_dir = "~/.rummy/personas",                -- Persona markdown directory
  skill_dir = "~/.rummy/skills",                    -- Skill markdown directory
})
```

All options are optional with sensible defaults.

## Statusline

The plugin exposes a statusline component that displays: persona and model alias, turn number, status icon, status text, token usage, cost, and yolo indicator.

### Native statusline

```lua
vim.o.statusline = "%f %m %= %{%v:lua.require('rummy.statusline').text()%} "
```

### Lualine

```lua
require("lualine").setup({
  sections = {
    lualine_x = { require("rummy").statusline },
  },
})
```

### Statusline segments

| Segment | Example | Description |
|---|---|---|
| Identity | `Coder:Sonnet` | Persona name, model alias |
| Turn | `[3] 󰔟 Thinking...` | Turn number, status icon, status text |
| Tokens | `↓12.5k ↑1.2k` | Input/output token counts |
| Cost | `$0.0342` | Cumulative run cost |
| Yolo | `󰈻` | Shown when yolo mode is active |

## Architecture

rummy.nvim is a thin Neovim client for the Rummy agent service. All AI logic lives server-side. The plugin handles user input capture, JSON-RPC 2.0 transport (over stdin/stdout to a headless background process, then WebSocket to the server), UI rendering with box-drawing fold markers, and local state management for context visibility.

See [ARCHITECTURE.md](./ARCHITECTURE.md) for the full design document, RPC protocol specification, module map, finding resolution lifecycle, and file visibility model.

## Development

```
make test
```

Tests use [plenary.nvim](https://github.com/nvim-lua/plenary.nvim)'s busted runner via a headless Neovim instance. The test structure:

- `tests/rummy/` -- unit specs (patch parsing, selection, UI rendering, model selection, etc.)
- `tests/` -- integration and end-to-end lifecycle tests

## License

MIT
