local M = {}

local function map_if_empty(mode, lhs, rhs, desc)
  local maps = vim.api.nvim_get_keymap(mode)
  for _, map in ipairs(maps) do
    if map.lhs == lhs then return end
  end
  vim.keymap.set(mode, lhs, rhs, { desc = desc, silent = true })
end

M.setup = function()
  -- Default keymaps for Rummy
  map_if_empty("n", "<leader>aa", ":AI<CR>", "Rummy: Toggle Modal")
  map_if_empty("n", "<leader>a?", ":AI? ", "Rummy: Ask Mode")
  map_if_empty("n", "<leader>a:", ":AI: ", "Rummy: Act Mode")
  map_if_empty("n", "<leader>a!", ":AI! ", "Rummy: Run Mode")

  map_if_empty("n", "<leader>af", ":AI???? ", "Rummy: Fork Run")
  map_if_empty("n", "<leader>aN", ":AI?? ", "Rummy: New Session")
  map_if_empty("n", "<leader>ad", ":AI??? ", "Rummy: Dumb/No Context")
  map_if_empty("n", "<leader>ab", ":AI... ", "Rummy: BTW Inject")

  map_if_empty("n", "<leader>ax", ":AI/stop<CR>", "Rummy: Stop Run")
  map_if_empty("n", "<leader>aX", ":AI/clear<CR>", "Rummy: Abort & Clear Run")
  map_if_empty("n", "<leader>ap", ":RummyPersona<CR>", "Rummy: Select Persona")
  map_if_empty("n", "<leader>am", ":RummyModel<CR>", "Rummy: Select Model")

  -- Run Management
  map_if_empty("n", "<leader>ar", ":RummyRuns<CR>", "Rummy: Switch Run")
  vim.keymap.set("n", "<leader>aR", function()
    -- Pre-fill with this buffer's run. No global fallback — if the
    -- buffer has no run, the command line opens empty and RummyRename
    -- will refuse on its own.
    local run = require("rummy.run_tab").current_alias() or vim.b.rummy_run or ""
    vim.api.nvim_feedkeys(":RummyRename " .. run, "n", false)
  end, { desc = "Rummy: Rename Run", silent = false })
  map_if_empty("n", "<leader>as", ":RummySkill<CR>", "Rummy: Toggle Skills")
  map_if_empty("n", "<leader>aY", ":RummyYolo<CR>", "Rummy: Toggle Yolo")

  -- Arrow Controls
  map_if_empty("n", "<leader>a<Up>", ":RummyTempUp<CR>", "Rummy: Temperature Up")
  map_if_empty("n", "<leader>a<Down>", ":RummyTempDown<CR>", "Rummy: Temperature Down")
  map_if_empty("n", "<leader>a<Right>", ":RummyContextUp<CR>", "Rummy: Context Up")
  map_if_empty("n", "<leader>a<Left>", ":RummyContextDown<CR>", "Rummy: Context Down")

  -- Context Management
  map_if_empty("n", "<leader>aA", ":RummyActive<CR>", "Rummy: Set Active")
  map_if_empty("n", "<leader>aI", ":RummyIgnore<CR>", "Rummy: Set Ignored")
  map_if_empty("n", "<leader>aO", ":RummyReadOnly<CR>", "Rummy: Set ReadOnly")
  map_if_empty("n", "<leader>aD", ":RummyDrop<CR>", "Rummy: Drop from Context")

  -- Diff Management
  map_if_empty("n", "<leader>ay", ":RummyAccept<CR>", "Rummy: Accept Proposal")
  map_if_empty("n", "<leader>ae", ":RummyAcceptEdits<CR>", "Rummy: Accept My Edits")
  map_if_empty("n", "<leader>an", ":RummyReject<CR>", "Rummy: Reject Change")
  map_if_empty("n", "<leader>a]", ":RummyNext<CR>", "Rummy: Next Diff")
  map_if_empty("n", "<leader>a[", ":RummyPrev<CR>", "Rummy: Prev Diff")

  -- Test
  map_if_empty("n", "<leader>at", ":RummyTest ", "Rummy: Set/Run Test")
  map_if_empty("n", "<leader>aT", ":RummyTestAuto<CR>", "Rummy: Auto-Send Test Results")

  -- Info
  map_if_empty("n", "<leader>aF", ":RummyFiles<CR>", "Rummy: List Files")
  map_if_empty("n", "<leader>aS", ":RummyStatus<CR>", "Rummy: File Status")

  -- Visual mode mappings (keep '<,'> range so selection is captured)
  map_if_empty("v", "<leader>a?", ":AI? ", "Rummy: Ask Mode (Selection)")
  map_if_empty("v", "<leader>a:", ":AI: ", "Rummy: Act Mode (Selection)")
  map_if_empty("v", "<leader>a!", ":AI! ", "Rummy: Run Mode (Selection)")
end

return M
