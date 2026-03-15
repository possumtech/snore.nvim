local M = {}

M.setup = function()
  -- Helper for polite keymaps: only set if not already mapped
  local function map_if_empty(mode, lhs, rhs, desc)
    local existing = vim.fn.mapcheck(lhs, mode)
    if existing == "" then
      vim.keymap.set(mode, lhs, rhs, { desc = desc, silent = false })
    end
  end

  -- Use the AI shorthands for better user experience
  map_if_empty("n", "<leader>aa", ":AI<CR>", "SNORE: Toggle Modal")
  map_if_empty("n", "<leader>a?", ":AI? ", "SNORE: Ask Mode")
  map_if_empty("n", "<leader>a:", ":AI: ", "SNORE: Act Mode")
  map_if_empty("n", "<leader>a!", ":AI! ", "SNORE: Run Mode")
  
  map_if_empty("n", "<leader>aX", ":AI/clear<CR>", "SNORE: Clear Session")
  map_if_empty("n", "<leader>ax", ":AI/stop<CR>", "SNORE: Stop Generation")
  map_if_empty("n", "<leader>ag", ":AI/agent<CR>", "SNORE: Select Agent")
  
  map_if_empty("n", "<leader>aD", ":SnoreAccept<CR>", "SNORE: Accept Change")
  map_if_empty("n", "<leader>ad", ":SnoreReject<CR>", "SNORE: Reject Change")
  map_if_empty("n", "<leader>an", ":SnoreNext<CR>", "SNORE: Next Diff")
  map_if_empty("n", "<leader>ap", ":SnorePrev<CR>", "SNORE: Prev Diff")
  
  map_if_empty("n", "<leader>at", ":AI/tree<CR>", "SNORE: Context Tree")
  map_if_empty("n", "<leader>aT", ":AI/Tree<CR>", "SNORE: Full Context")
  map_if_empty("n", "<leader>aN", ":SnoreNextTask<CR>", "SNORE: Perform Next Task")

  -- Visual mode bindings
  map_if_empty("v", "<leader>a?", ":<C-U>AI? ", "SNORE: Ask Mode (Selection)")
  map_if_empty("v", "<leader>a:", ":<C-U>AI: ", "SNORE: Act Mode (Selection)")
  map_if_empty("v", "<leader>a!", ":<C-U>AI! ", "SNORE: Run Mode (Selection)")
end

return M
