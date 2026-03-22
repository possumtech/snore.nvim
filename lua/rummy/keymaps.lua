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

  map_if_empty("n", "<leader>aX", ":AI/clear<CR>", "Rummy: Clear Session")
  map_if_empty("n", "<leader>ax", ":AI/stop<CR>", "Rummy: Stop Generation")
  map_if_empty("n", "<leader>ap", ":RummyPersona<CR>", "Rummy: Select Persona")
  map_if_empty("n", "<leader>am", ":RummyModels<CR>", "Rummy: Select Model")

  -- Context Management
  map_if_empty("n", "<leader>aA", ":RummyActive<CR>", "Rummy: Set Active")
  map_if_empty("n", "<leader>aI", ":RummyIgnore<CR>", "Rummy: Set Ignored")
  map_if_empty("n", "<leader>aR", ":RummyReadOnly<CR>", "Rummy: Set ReadOnly")
  map_if_empty("n", "<leader>aD", ":RummyDrop<CR>", "Rummy: Drop from Context")

  -- Diff Management
  map_if_empty("n", "<leader>ay", ":RummyAccept<CR>", "Rummy: Accept Change")
  map_if_empty("n", "<leader>an", ":RummyReject<CR>", "Rummy: Reject Change")
  map_if_empty("n", "<leader>a]", ":RummyNext<CR>", "Rummy: Next Diff")
  map_if_empty("n", "<leader>a[", ":RummyPrev<CR>", "Rummy: Prev Diff")

  map_if_empty("n", "<leader>at", ":AI/tree<CR>", "Rummy: Context Tree")
  map_if_empty("n", "<leader>aT", ":AI/Tree<CR>", "Rummy: Full Context")
  map_if_empty("n", "<leader>aN", ":RummyNextTask<CR>", "Rummy: Perform Next Task")

  -- Visual mode mappings
  map_if_empty("v", "<leader>a?", ":<C-U>AI? ", "Rummy: Ask Mode (Selection)")
  map_if_empty("v", "<leader>a:", ":<C-U>AI: ", "Rummy: Act Mode (Selection)")
  map_if_empty("v", "<leader>a!", ":<C-U>AI! ", "Rummy: Run Mode (Selection)")
end

return M
