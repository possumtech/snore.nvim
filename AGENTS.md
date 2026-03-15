# SNORE.nvim

## The Plan

I need a standard best practices neovim plugin with the following functionality:

* Interact with SNORE WebSocket (port 3045 / ~/repo/snore/main)
* Implement the functionality shown below, leveraging SNORE as the agent service:
* The keyboard shortcuts must be offered in the best practice way for a neovim plugin, politely, as an encouraged option.
* This plugin is being built in coordination with the development of SNORE, so expect the service to not work.
* I'll be passing communications back and forth between this and that project.
* It's important to keep this project as lean as possible, relying on SNORE to handle all functionality that's not directly NVIM-related.
* a demo.sh that allows me to test out the plugin isolated from my local nvim ecosystem.
* robust unit, integration, and e2e testing (no mocking on e2e!)

### Commands

| Implemented | Action | Primary Command | AI Shortcut | Keybinding | Description |
| - [ ] | :--- | :--- | :--- | :--- | :--- |
| - [ ] | **Interaction** | | | | |
| - [ ] | **Toggle Modal** | `:SnoreToggle` | `:AI` (empty) | `<leader>aa` | Open/close the interaction history modal. |
| - [ ] | **Ask Mode** | `:SnoreAsk [prompt]`| `:AI? [prompt]`| `<leader>a?` | Inquiry mode; read-only discovery actions only. |
| - [ ] | **Act Mode** | `:SnoreAct [prompt]`| `:AI: [prompt]`| `<leader>a:` | Action mode; surgical edits and system commands. |
| - [ ] | **Run Mode** | `:SnoreRun [cmd]` | `:AI! [cmd]` | `<leader>a!` | Intelligent run; executes selection or command. |
| - [ ] | **Session** | | | | |
| - [ ] | Clear Session | `:SnoreClear` | `:AI/clear` | `<leader>aX` | Reset session history and clear all turns. |
| - [ ] | Stop Generation | `:SnoreStop` | `:AI/stop` | `<leader>ax` | Interrupt current LLM stream or reset idle state. |
| - [ ] | Switch Model | `:SnoreModel [alias]`| `:AI/model` | - | Choose from configured model aliases. |
| - [ ] | Select Agent | `:SnoreAgent` | `:AI/agent` | `<leader>ag` | Choose from available agent personas. |
| - [ ] | **Diff Management** | | | | |
| - [ ] | Accept Change | `:SnoreAccept` | `:AI/accept` | `<leader>aD` | Apply the current surgical edit and save file. |
| - [ ] | Reject Change | `:SnoreReject` | `:AI/reject` | `<leader>ad` | Discard the current pending edit. |
| - [ ] | Next Diff | `:SnoreNext` | `:AI/next` | `<leader>an` | Jump to the next pending surgical edit. |
| - [ ] | Prev Diff | `:SnorePrev` | `:AI/prev` | `<leader>ap` | Jump to the previous pending surgical edit. |
| - [ ] | **Context & Discovery** | | | | |
| - [ ] | Active Context | `:SnoreActive [file]`| `:AI/active` | - | Add current buffer or pattern to active context. |
| - [ ] | ReadOnly Context | `:SnoreReadOnly [file]` | `:AI/readOnly` | - | Add current buffer or pattern to read-only context. |
| - [ ] | Ignore Context | `:SnoreIgnore [file]` | `:AI/ignore` | - | Exclude buffer or pattern from context. |
| - [ ] | Context Tree | `:SnoreTree` | `:AI/tree` | `<leader>at` | Select from active/read files in context. |
| - [ ] | Full Context | `:SnoreFullTree` | `:AI/Tree` | `<leader>aT` | Select from all mapped files in the project. |
| - [ ] | **Roadmap & Meta** | | | | |
| - [ ] | Perform Next Task| `:SnoreNextTask` | `:AI/next_task`| `<leader>aN` | Execute the first unchecked task in `AGENTS.md`. |
| - [ ] | Save Session | `:SnoreSave [name]` | `:AI/save` | - | Export current DOM to an XML file. |
| - [ ] | Load Session | `:SnoreLoad [name]` | `:AI/load` | - | Import a session from an XML file. |
| - [ ] | Run Tests | `:SnoreTest` | `:AI/test` | - | Execute the project test suite. |
| - [ ] | Ralph Loop | `:SnoreRalph` | `:AI/ralph` | - | Run the Ralph failure analysis loop. |

### AI Shortcut Shorthands

*   **`:AI`**: (No arguments) Calls `:SnoreToggle`.
*   **`:AI [prompt]`**: (With space) Calls `:SnoreAsk [prompt]`.
*   **`:AI? [prompt]`**: Calls `:SnoreAsk [prompt]`.
*   **`:AI: [prompt]`**: Calls `:SnoreAct [prompt]`.
*   **`:AI! [cmd]`**: Calls `:SnoreRun [cmd]`.
*   **`:AI/[sub] [args]`**: Calls the corresponding `:Snore[Sub]` command.
