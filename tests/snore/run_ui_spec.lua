local snore = require("snore")
local ui = require("snore.ui")

describe("snore.nvim ui/run rendering", function()
  before_each(function()
    snore.setup()
  end)

  it("renders a run and its turns with correct markdown levels and extmarks", function()
    vim.cmd("SnoreToggle")
    local bufnr = vim.fn.bufnr("SNORE History")
    
    local run_data = {
      id = "run-123",
      title = "System Review",
      turns = {
        {
          id = "turn-1",
          request = "Check status",
          content = "All systems green.",
          is_complete = true
        }
      }
    }

    ui.render_run(run_data)

    -- 1. Verify # Run header exists
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local found_run = false
    for _, l in ipairs(lines) do
      if l:match("^# Run: System Review") then found_run = true end
    end
    assert.is_true(found_run, "The # Run header must be present in the buffer")

    -- 2. Verify foldmethod is manual on the window
    local win = vim.fn.getwininfo(vim.fn.bufwinid(bufnr))[1].winid
    local foldmethod = vim.api.nvim_get_option_value("foldmethod", { win = win })
    assert.are.equals("manual", foldmethod, "Window should use foldmethod=manual")

    -- 3. Verify extmarks (highlights)
    local extmarks = vim.api.nvim_buf_get_extmarks(bufnr, -1, 0, -1, { details = true })
    local found_run_hl = false
    for _, em in ipairs(extmarks) do
      if em[4].line_hl_group == "SnoreRunHeader" then found_run_hl = true end
    end
    assert.is_true(found_run_hl, "Extmark for Run header background must be present")
  end)
end)
