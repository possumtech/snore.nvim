# rummy.nvim

Neovim interface for the Rummy agent service.

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "username/rummy.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  build = "luarocks install --local rummy.nvim-0.1.0-1.rockspec",
  config = function()
    -- Only call setup. Keymaps are NOT applied by default.
    require("rummy").setup()
  end
}
```

## Configuration

The plugin is "polite" by default and does not impose any keybindings. To use the recommended keybindings, add the following to your configuration:

```lua
require("rummy").apply_default_keymaps()
```

## Commands

| Command | AI Shorthand | Description |
|---|---|---|
| `:RummyToggle` | `:AI` (no args) | Toggle interaction modal |
| `:RummyAsk [prompt]` | `:AI? [prompt]` | Ask mode — inquiry |
| `:RummyAct [prompt]` | `:AI: [prompt]` | Act mode — surgical edits |
| `:RummyRun [cmd]` | `:AI! [cmd]` | Run mode — execute, capture, send |
| `:RummyClear` | `:AI/clear` | Clear session |
| `:RummyStop` | `:AI/stop` | Stop generation |
| `:RummyModel` | `:AI/model` | Select model |
| `:RummyPersona` | `:AI/persona` | Select persona |
| `:RummyActive [file]` | `:AI/active` | Set file to active context |
| `:RummyReadOnly [file]` | `:AI/readOnly` | Set file to read-only context |
| `:RummyIgnore [file]` | `:AI/ignore` | Exclude file from context |
| `:RummyDrop [file]` | `:AI/drop` | Demote file to mappable |
| `:RummyAccept` | `:AI/accept` | Accept pending diff |
| `:RummyReject` | `:AI/reject` | Reject pending diff |
| `:RummyNext` | `:AI/next` | Next diff |
| `:RummyPrev` | `:AI/prev` | Previous diff |
| `:RummyName [label]` | `:AI/name` | Label current run |
| `:RummyRuns` | `:AI/runs` | List/switch labeled runs |
| `:RummyRename <old> <new>` | `:AI/rename` | Rename a run label |
| `:RummyDelete <label>` | `:AI/delete` | Delete a run label |
| `:RummyTest [cmd]` | `:AI/test` | Set test command (with args) or run saved test (no args) |
| `:RummyTestAuto` | `:AI/testAuto` | Run saved test and auto-send results to model |

### Prefix Modifiers

Double the prefix for a new session, triple for no context, quadruple to fork:

| Modifier | Ask | Act | Run |
|---|---|---|---|
| Standard | `:AI?` | `:AI:` | `:AI!` |
| New session | `:AI??` | `:AI::` | `:AI!!` |
| No context | `:AI???` | `:AI:::` | `:AI!!!` |
| Fork | `:AI????` | `:AI::::` | `:AI!!!!` |

## Keybindings

| Mode | Key | Action |
|---|---|---|
| n | `<leader>aa` | Toggle Modal |
| n | `<leader>a?` | Ask Mode |
| n | `<leader>a:` | Act Mode |
| n | `<leader>a!` | Run Mode |
| n | `<leader>aX` | Clear Session |
| n | `<leader>ax` | Stop Generation |
| n | `<leader>am` | Select Model |
| n | `<leader>ap` | Select Persona |
| n | `<leader>aA` | Set Active Context |
| n | `<leader>aR` | Set ReadOnly Context |
| n | `<leader>aI` | Ignore from Context |
| n | `<leader>aD` | Drop from Context |
| n | `<leader>ay` | Accept Diff |
| n | `<leader>an` | Reject Diff |
| n | `<leader>a]` | Next Diff |
| n | `<leader>a[` | Prev Diff |
| n | `<leader>at` | Set/Run Test |
| n | `<leader>aT` | Auto-Send Test Results |
| v | `<leader>a?` | Ask with Selection |
| v | `<leader>a:` | Act with Selection |
| v | `<leader>a!` | Run with Selection |

## Architecture

See [ARCHITECTURE.md](./ARCHITECTURE.md) for design decisions, RPC protocol, module map, and visibility model.
