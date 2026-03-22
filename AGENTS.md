# Rummy.nvim

## The Plan

I need a standard best practices neovim plugin with the following functionality:

* Interact with Rummy WebSocket (port 3045 / ~/repo/rummy/main)
* Implement the functionality shown below, leveraging Rummy as the agent service:
* The keyboard shortcuts must be offered in the best practice way for a neovim plugin, politely, as an encouraged option.
* This plugin is being built in coordination with the development of Rummy, so expect the service to not work.
* I'll be passing communications back and forth between this and that project.
* It's important to keep this project as lean as possible, relying on Rummy to handle all functionality that's not directly NVIM-related.
* a demo.sh that allows me to test out the plugin isolated from my local nvim ecosystem.
* robust unit, integration, and e2e testing (no mocking on e2e!)

### Commands

| Implemented | Action | Primary Command | AI Shortcut | Keybinding | Description |
| - [ ] | :--- | :--- | :--- | :--- | :--- |
| - [ ] | **Interaction** | | | | |
| - [ ] | **Toggle Modal** | `:RummyToggle` | `:AI` (empty) | `<leader>aa` | Open/close the interaction history modal. |
| - [ ] | **Ask Mode** | `:RummyAsk [prompt]`| `:AI? [prompt]`| `<leader>a?` | Inquiry mode; read-only discovery actions only. |
| - [ ] | **Act Mode** | `:RummyAct [prompt]`| `:AI: [prompt]`| `<leader>a:` | Action mode; surgical edits and system commands. |
| - [ ] | **Run Mode** | `:RummyRun [cmd]` | `:AI! [cmd]` | `<leader>a!` | Intelligent run; executes selection or command. |
| - [ ] | **Session** | | | | |
| - [ ] | Clear Session | `:RummyClear` | `:AI/clear` | `<leader>aX` | Reset session history and clear all turns. |
| - [ ] | Stop Generation | `:RummyStop` | `:AI/stop` | `<leader>ax` | Interrupt current LLM stream or reset idle state. |
| Switch Model | `:RummyModels`| `:AI/models` | `<leader>am` | Choose from configured model aliases. |
| Select Persona | `:RummyPersona` | `:AI/persona` | `<leader>ap` | Choose from available markdown personas. |
| **Diff Management** | | | | |
| Accept Change | `:RummyAccept` | `:AI/accept` | `<leader>ay` | Apply the current surgical edit and save file. |
| Reject Change | `:RummyReject` | `:AI/reject` | `<leader>an` | Discard the current pending edit. |
| Next Diff | `:RummyNext` | `:AI/next` | `<leader>a]` | Jump to the next pending surgical edit. |
| Prev Diff | `:RummyPrev` | `:AI/prev` | `<leader>a[` | Jump to the previous pending surgical edit. |
| **Context & Discovery** | | | | |
| Active Context | `:RummyActive [file]`| `:AI/active` | `<leader>aA` | Add current buffer or pattern to active context. |
| ReadOnly Context | `:RummyReadOnly [file]` | `:AI/readOnly` | `<leader>aR` | Add current buffer or pattern to read-only context. |
| Ignore Context | `:RummyIgnore [file]` | `:AI/ignore` | `<leader>aI` | Exclude buffer or pattern from context. |
| Drop Context | `:RummyDrop [file]` | `:AI/drop` | `<leader>aD` | Demote buffer/pattern to mappable state. |

| - [ ] | Context Tree | `:RummyTree` | `:AI/tree` | `<leader>at` | Select from active/read files in context. |
| - [ ] | Full Context | `:RummyFullTree` | `:AI/Tree` | `<leader>aT` | Select from all mapped files in the project. |
| - [ ] | **Roadmap & Meta** | | | | |
| - [ ] | Perform Next Task| `:RummyNextTask` | `:AI/next_task`| `<leader>aN` | Execute the first unchecked task in `AGENTS.md`. |
| - [ ] | Save Session | `:RummySave [name]` | `:AI/save` | - | Export current DOM to an XML file. |
| - [ ] | Load Session | `:RummyLoad [name]` | `:AI/load` | - | Import a session from an XML file. |
| - [ ] | Run Tests | `:RummyTest` | `:AI/test` | - | Execute the project test suite. |
| - [ ] | Ralph Loop | `:RummyRalph` | `:AI/ralph` | - | Run the Ralph failure analysis loop. |

### AI Shortcut Shorthands

*   **`:AI`**: (No arguments) Calls `:RummyToggle`.
*   **`:AI [prompt]`**: (With space) Calls `:RummyAsk [prompt]`.
*   **`:AI? [prompt]`**: Calls `:RummyAsk [prompt]`.
*   **`:AI: [prompt]`**: Calls `:RummyAct [prompt]`.
*   **`:AI! [cmd]`**: Calls `:RummyRun [cmd]`.
*   **`:AI/[sub] [args]`**: Calls the corresponding `:Rummy[Sub]` command.

## Visual Selection Protocol

### 1. Multi-Mode Selection Capture
Supports all Neovim visual modes:
*   **Character (`v`)**: Precise start/end coordinates.
*   **Line (`V`)**: Automatic column 1 to line-length range.
*   **Block (`<C-V>`)**: Rectangular multiline capture.

### 2. Selection Envelope (Ask/Act)
When a selection is active, the prompt is wrapped in a `<selection>` tag:
` <selection file="[abs_path]" first_row="[r1]" first_col="[c1]" final_row="[r2]" final_col="[c2]">[TEXT]</selection>[ANNOTATION]`

### 3. Intelligent Run Mode (`AI!`)
*   **Command Logic**: 
    *   If `[annotation]` provided: `Command = [annotation]`, `Parameters = [selection]`.
    *   If no `[annotation]`: `Command = [selection]`.
*   **Execution Flow**:
    1.  Execute resolved command locally.
    2.  Capture stdout/stderr.
    3.  Prompt: `Send to [displayAlias]? (Enter message or ESC to cancel)`.
*   **Outgoing Packet**:
    `<selection command="[resolved_cmd]">[OUTPUT]</selection>[MESSAGE]`
