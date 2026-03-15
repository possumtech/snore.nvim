local M = {}

M.setup = function()
  -- Helper for polite keymaps: only set if not already mapped
  local function map_if_empty(mode, lhs, rhs, desc)
    local existing = vim.fn.mapcheck(lhs, mode)
    if existing == "" then
      vim.keymap.set(mode, lhs, rhs, { desc = desc, silent = true })
    end
  end

  map_if_empty("n", "<leader>aa", ":SnoreToggle<CR>", "SNORE: Toggle Modal")
  -- For commands that expect user input, we don't put <CR>
  map_if_empty("n", "<leader>a?", ":SnoreAsk ", "SNORE: Ask Mode")
  map_if_empty("n", "<leader>a:", ":SnoreAct ", "SNORE: Act Mode")
  map_if_empty("n", "<leader>a!", ":SnoreRun ", "SNORE: Run Mode")
  map_if_empty("n", "<leader>aX", ":SnoreClear<CR>", "SNORE: Clear Session")
  map_if_empty("n", "<leader>ax", ":SnoreStop<CR>", "SNORE: Stop Generation")
  map_if_empty("n", "<leader>ag", ":SnoreAgent<CR>", "SNORE: Select Agent")
  map_if_empty("n", "<leader>aD", ":SnoreAccept<CR>", "SNORE: Accept Change")
  map_if_empty("n", "<leader>ad", ":SnoreReject<CR>", "SNORE: Reject Change")
  map_if_empty("n", "<leader>an", ":SnoreNext<CR>", "SNORE: Next Diff")
  map_if_empty("n", "<leader>ap", ":SnorePrev<CR>", "SNORE: Prev Diff")
  map_if_empty("n", "<leader>at", ":SnoreTree<CR>", "SNORE: Context Tree")
  map_if_empty("n", "<leader>aT", ":SnoreFullTree<CR>", "SNORE: Full Context")
  map_if_empty("n", "<leader>aN", ":SnoreNextTask<CR>", "SNORE: Perform Next Task")

  -- Visual mode bindings
  map_if_empty("v", "<leader>a?", ":<C-U>SnoreAsk ", "SNORE: Ask Mode (Selection)")
  map_if_empty("v", "<leader>a:", ":<C-U>SnoreAct ", "SNORE: Act Mode (Selection)")
  map_if_empty("v", "<leader>a!", ":<C-U>SnoreRun ", "SNORE: Run Mode (Selection)")
end

return M
