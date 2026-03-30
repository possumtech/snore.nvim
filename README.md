# rummy.nvim

Neovim client for [Rummy](https://github.com/possumtech/rummy), an AI agent service that turns your editor into a multi-model code synthesis environment. All inference, orchestration, and state management lives server-side — the plugin is a thin, vim-native interface over JSON-RPC 2.0.

<!-- panvimdoc-ignore-start -->

> [!NOTE]
> This plugin requires a running [Rummy server](https://github.com/possumtech/rummy). See the server repo for setup instructions.

<!-- panvimdoc-ignore-end -->

## Features

- **Three interaction modes** — Ask (`?`), Act (`:`), Run (`!`) with visual selection support
- **Native vimdiff resolution** — proposed edits open in a dedicated diff tab with `do`/`dp`, accept/reject, and a third "accept my edits" mode
- **Multi-run sessions** — server-managed runs with fork, rename, and run switching
- **Yolo mode** — auto-accept all proposed changes and commands without prompting
- **Real-time statusline** — model, turn status, token usage, cost, file visibility
- **Personas and skills** — load persona instructions and toggle skill modules from markdown files
- **File visibility controls** — mark files as active, read-only, or ignored with sign column indicators
- **Foldable history modal** — box-drawing fold markers that never collide with content markdown
- **Server-owned state** — temperature, context window, cumulative usage, run naming — all managed server-side via RPC

## Requirements

- **Neovim >= 0.10**
- [plenary.nvim](https://github.com/nvim-lua/plenary.nvim)
- A running [Rummy server](https://github.com/possumtech/rummy) (default `localhost:3044`)
- A [Nerd Font](https://www.nerdfonts.com/) _(optional, for statusline icons)_

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "possumtech/rummy.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  config = function()
    require("rummy").setup()
    require("rummy").apply_default_keymaps()
  end,
}
```

<details>
<summary>With custom options</summary>

```lua
{
  "possumtech/rummy.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  config = function()
    require("rummy").setup({
      port = 3044,
      persona = "coder",
      skills = { "testing", "refactoring" },
    })
    require("rummy").apply_default_keymaps()
  end,
}
```

</details>

> [!TIP]
> All keybindings include descriptive labels.
> [which-key.nvim](https://github.com/folke/which-key.nvim) will surface the
> full `<leader>a` tree automatically.

## Quick Start

```
1. Start the Rummy server on port 3044
2. Open Neovim

:AI? What does this function do?       " Ask a question
:AI: Fix the null check in parse()     " Request an edit
:AI! make test                         " Run a command and analyze output
<leader>aa                             " Toggle history modal
```

## Usage

### The `:AI` Metacommand

Every interaction flows through a single command. The first character after `:AI` determines the mode:

| Prefix | Mode | Description |
|--------|------|-------------|
| `?` | Ask | Inquiry — no code changes |
| `:` | Act | Surgical edits via unified diff |
| `!` | Run | Execute shell command, send output to model |
| `...` | BTW | Inject a message into the active run |

Repeat the prefix to modify behavior:

| Modifier | Example | Effect |
|----------|---------|--------|
| Double | `:AI??` | New session (reset context) |
| Triple | `:AI???` | No context (bare prompt) |
| Quadruple | `:AI????` | Fork (branch from current run) |

Slash subcommands route to plugin commands: `:AI/stop`, `:AI/clear`, `:AI/model`, etc.

### Diff Resolution

When the model proposes edits, a dedicated tab opens with the original file on the left and the proposed changes on the right. Standard vimdiff workflow applies:

| Key | Action |
|-----|--------|
| `do` / `dp` | Obtain / put individual hunks |
| `]c` / `[c` | Jump between changes |
| `<leader>ay` | Accept the proposal (write right buffer) |
| `<leader>ae` | Accept your edits (write left buffer after manual changes) |
| `<leader>an` | Reject the change |
| `<leader>a]` / `<leader>a[` | Navigate between queued diffs |

### Yolo Mode

Toggle with `<leader>aY`. When active, all proposed diffs and commands are auto-accepted without prompting. The statusline shows `󰈻` as a warning.

### Visual Selection

All interaction modes work with visual selections. Select text, then use the same keybindings — the selection is captured as XML context and sent alongside the prompt.

## Keybindings

All keymaps live under `<leader>a`. They are **polite** — only applied when you call `require("rummy").apply_default_keymaps()`, and never overwrite existing mappings.

| Key | Action | | Key | Action |
|-----|--------|-|-----|--------|
| `aa` | Toggle modal | | `af` | Fork run |
| `a?` | Ask | | `aN` | New session |
| `a:` | Act | | `ad` | No context |
| `a!` | Run | | `ab` | BTW inject |
| `ax` | Stop | | `aX` | Clear session |
| `am` | Select model | | `ap` | Select persona |
| `ar` | Switch run | | `aR` | Rename run |
| `as` | Toggle skills | | `aY` | Toggle yolo |
| `ay` | Accept diff | | `an` | Reject diff |
| `ae` | Accept edits | | `a]` `a[` | Next / prev diff |
| `aA` | Set active | | `aO` | Set read-only |
| `aI` | Set ignored | | `aD` | Drop from context |
| `aF` | List files | | `aS` | File status |
| `at` | Set/run test | | `aT` | Auto-send test |
| `a↑` `a↓` | Temperature | | `a→` `a←` | Context window |

Visual mode: `a?`, `a:`, `a!` capture the selection.

## Commands

<details>
<summary>Full command reference</summary>

### Interaction

| Command | Shorthand | Description |
|---------|-----------|-------------|
| `RummyToggle` | `:AI` | Toggle history modal |
| `RummyAsk` | `:AI?` | Ask mode (supports range, `!` for no context) |
| `RummyAct` | `:AI:` | Act mode (supports range, `!` for no context) |
| `RummyRun` | `:AI!` | Run mode (supports range) |
| `RummyAskNew` | `:AI??` | Ask with new session |
| `RummyActNew` | `:AI::` | Act with new session |
| `RummyAskDumb` | `:AI???` | Ask with no project context |
| `RummyActDumb` | `:AI:::` | Act with no project context |
| `RummyAskFork` | `:AI????` | Ask, forking current run |
| `RummyActFork` | — | Act, forking current run |
| `RummyFork` | `:AI::::` | Fork (alias for ActFork) |

### Session & Runs

| Command | Shorthand | Description |
|---------|-----------|-------------|
| `RummyClear` | `:AI/clear` | Clear current session |
| `RummyStop` | `:AI/stop` | Stop generation, abort pending diffs |
| `RummyModel` | `:AI/model` | Select model (picker or `:RummyModel sonnet`) |
| `RummyPersona` | `:AI/persona` | Pick persona from markdown files |
| `RummyRuns` | `:AI/runs` | List and switch between runs |
| `RummyRename` | `:AI/rename` | Rename current run (`[a-z_]`, max 20 chars) |
| `RummySkill` | `:AI/skill` | Toggle skills (`+name`, `-name`, or picker) |

### Context & Files

| Command | Description |
|---------|-------------|
| `RummyActive` | Set file/glob to active (editable) |
| `RummyReadOnly` | Set file/glob to read-only |
| `RummyIgnore` | Exclude file/glob from context |
| `RummyDrop` | Remove file override, revert to default |
| `RummyFiles` | Request project file tree from server |
| `RummyStatus` | Query visibility status of a file |

### Diff & Test

| Command | Description |
|---------|-------------|
| `RummyAccept` | Accept pending diff |
| `RummyAcceptEdits` | Accept your manual edits from the diff buffer |
| `RummyReject` | Reject pending diff |
| `RummyNext` / `RummyPrev` | Navigate queued diffs |
| `RummyYolo` | Toggle auto-accept mode |
| `RummyTest` | With args: set test command. Without: run saved command. |
| `RummyTestAuto` | Run saved test and auto-send results |

### Meta

| Command | Description |
|---------|-------------|
| `RummyInit` | Initialize project connection |
| `RummyPing` | Ping the server |
| `RummyDiscover` | Request server capabilities |
| `RummyTempUp` / `RummyTempDown` | Adjust temperature (server-owned) |
| `RummyContextUp` / `RummyContextDown` | Adjust context window (server-owned) |

</details>

## Configuration

```lua
require("rummy").setup({
  host = "127.0.0.1",                              -- Server host
  port = 3044,                                      -- Server port
  log_path = "/tmp/rummy_client.log",               -- Client log
  background_log_path = "/tmp/rummy_background.log", -- Background process log
  persona_dir = "~/.rummy/personas",                -- Persona markdown directory
  skill_dir = "~/.rummy/skills",                    -- Skill markdown directory
  persona = nil,                                    -- Auto-load persona by name
  skills = {},                                      -- Auto-load skills by name
})
```

All options are optional. The defaults above are the actual defaults.

## Statusline

The plugin exposes a statusline provider that shows the current model, turn status, token usage, cost, and mode indicators.

### Lualine

```lua
require("lualine").setup({
  sections = {
    lualine_x = { require("rummy").statusline },
  },
})
```

### Native statusline

```lua
vim.o.statusline = "%f %m %= %{%v:lua.require('rummy.statusline').native()%} "
```

### Segments

| Segment | Example | Description |
|---------|---------|-------------|
| Identity | `Coder:Sonnet` | Persona and model alias |
| Turn | `[3] 󰔟` | Turn number and status icon |
| Tokens | `↓12.5k ↑1.2k` | Prompt / completion tokens |
| Cost | `$0.03` | Cumulative run cost |
| Yolo | `󰈻` | Shown when yolo mode is active |

The statusline is empty until the first interaction — no visual noise in buffers that aren't using Rummy.

## Highlight Groups

All highlight groups use `default = true`, so your colorscheme or manual `nvim_set_hl` calls take precedence.

<details>
<summary>Full list</summary>

**Statusline**: `RummyStatus_Active`, `RummyStatus_ReadOnly`, `RummyStatus_Mappable`, `RummyStatus_Ignored`, `RummyStatus_Default`, `RummyStatus_Yolo`

**Signs**: `RummySignActive`, `RummySignReadOnly`, `RummySignIgnored`, `RummySignMappable`

**HUD**: `RummyHudBorder`, `RummyHudText`, `RummyVirtualText`

**Modal**: `RummyRunHeader`, `RummyTurnHeader`, `RummyBlock_SUMMARY`, `RummyBlock_REQUEST`, `RummyBlock_KNOWN`, `RummyBlock_CONTEXT`, and per-packet groups (`RummyBlock_HISTORY`, `RummyBlock_HEADERS`, etc.)

</details>

## Architecture

rummy.nvim is a thin client. All inference, tool orchestration, and session state live in the [Rummy server](https://github.com/possumtech/rummy). The plugin communicates over JSON-RPC 2.0 via a headless background Neovim process that maintains a WebSocket connection to the server.

```
 Neovim (UI)  ←stdin/stdout→  Background nvim  ←WebSocket→  Rummy server
```

The server sends a single `run/state` notification per turn containing the full state snapshot: summary, history, proposed changes, and telemetry. The client renders it, queues proposed items for resolution, and sends `run/resolve` RPCs back.

See [ARCHITECTURE.md](./ARCHITECTURE.md) for the full protocol specification, module map, and design decisions.

## Development

```
make test       # Unit tests (plenary busted, headless)
make e2e        # Live tests against running server
make scenarios  # Full scenario suite against running server
```

```
lua/rummy/
├── init.lua              # Entry point, setup()
├── config.lua            # Configuration defaults
├── client.lua            # JSON-RPC client, notification dispatch
├── background_client.lua # Headless WebSocket bridge
├── commands.lua          # All user commands
├── keymaps.lua           # Default keybindings
├── ui.lua                # History modal rendering
├── diff.lua              # Vimdiff resolution workflow
├── patch.lua             # Unified diff parser/applicator
├── hud.lua               # Floating notifications, signs, virtual text
├── statusline.lua        # Statusline provider
└── selection.lua         # Visual selection capture
```

## License

MIT
