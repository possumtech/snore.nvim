# snore.nvim

Neovim interface for the SNORE agent service.

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "username/snore.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  build = "luarocks install --local snore.nvim-0.1.0-1.rockspec",
  config = function()
    -- Only call setup. Keymaps are NOT applied by default.
    require("snore").setup()
  end
}
```

## Configuration

The plugin is "polite" by default and does not impose any keybindings. To use the recommended keybindings, add the following to your configuration:

```lua
-- Apply the recommended SNORE keybindings
require("snore").apply_default_keymaps()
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
| `:SnoreToggle` | `:AI` | Toggle the interaction modal |
| `:SnoreAsk [p]`| `:AI? [p]` | Inquiry mode |
| `:SnoreAct [p]`| `:AI: [p]` | Action mode |
| `:SnoreRun [c]`| `:AI! [c]` | Intelligent run |
| `:SnoreClear` | `:AI/clear` | Reset session |
| `:SnoreStop` | `:AI/stop` | Interrupt generation |

## Protocol

Communication details can be found in [PROTOCOL.md](./PROTOCOL.md).
