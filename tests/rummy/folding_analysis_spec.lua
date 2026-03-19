local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim folding analysis", function()
  before_each(function()
    rummy.setup()
    -- Ensure window is open for fold commands to work
    if not (vim.api.nvim_get_current_win() and vim.api.nvim_win_is_valid(vim.api.nvim_get_current_win())) then
        ui.toggle()
    end
  end)

  it("analyzes folding after multiple turns", function()
    -- Turn 0
    ui.render_turn({
      id = "run1-0",
      display_id = "0",
      run_id = "run1",
      system = "System Prompt 0",
      request = "Request 0",
      content = "Answer 0",
      is_complete = true
    })

    -- Turn 1
    ui.render_turn({
      id = "run1-1",
      display_id = "1",
      run_id = "run1",
      system = "System Prompt 1",
      request = "Request 1",
      content = "Answer 1",
      is_complete = true
    })

    local bufnr = vim.fn.bufnr("Rummy History")
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    
    print("\n--- Buffer Content ---")
    for i, line in ipairs(lines) do
      local fold_level = vim.fn.foldlevel(i)
      local closed = vim.fn.foldclosed(i) ~= -1
      print(string.format("%2d [%d] %s %s", i, fold_level, closed and "C" or "O", line))
    end
    print("--- End Buffer ---\n")

    -- Validation logic will be added here after seeing the output
  end)
end)
