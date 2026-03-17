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
-- Apply the recommended Rummy keybindings
require("rummy").apply_default_keymaps()
```

### Keybindings Reference

| Mode | Keybinding | Action |
| :--- | :--- | :--- |
| Normal | `<leader>aa` | Toggle Interaction Modal |
| Normal | `<leader>a?` | Ask Mode (Inquiry) |
| Normal | `<leader>a:` | Act Mode (Surgical) |
| Normal | `<leader>a!` | Run Mode (Intelligent Run) |
| Normal | `<leader>aX` | Clear Session |
| Normal | `<leader>ax` | Stop Generation |
| Normal | `<leader>ag` | Select Agent Persona |
| Normal | `<leader>aD` | Accept Pending Diff |
| Normal | `<leader>ad` | Reject Pending Diff |
| Normal | `<leader>an` | Next Pending Diff |
| Normal | `<leader>ap` | Previous Pending Diff |
| Normal | `<leader>at` | Context Tree |
| Normal | `<leader>aT` | Full Project Context Tree |
| Normal | `<leader>aN` | Perform Next Task from AGENTS.md |

## Commands

| Command | Shorthand | Description |
| :--- | :--- | :--- |
| `:RummyToggle` | `:AI` | Toggle the interaction modal |
| `:RummyAsk [p]`| `:AI? [p]` | Inquiry mode |
| `:RummyAct [p]`| `:AI: [p]` | Action mode |
| `:RummyRun [c]`| `:AI! [c]` | Intelligent run |
| `:RummyClear` | `:AI/clear` | Reset session |
| `:RummyStop` | `:AI/stop` | Interrupt generation |

## Protocol

Communication details can be found in [PROTOCOL.md](./PROTOCOL.md).
