local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim ui/run rendering", function()
  before_each(function()
    rummy.setup()
  end)

  it("renders a turn with correct markdown levels and extmarks", function()
    vim.cmd("RummyToggle")
    local bufnr = vim.fn.bufnr("Rummy History")
    
    local turn_data = {
      sequence = 0,
      role = {
        system = "System Instructions",
        user = "User Question",
        assistant = {
          content = "Assistant response"
        }
      }
    }

    ui.render_json_turn("run-123", turn_data)
    local bufnr = vim.fn.bufnr("Rummy History")

    -- 1. Verify ## Turn header exists
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local found_turn = false
    for _, l in ipairs(lines) do
      if l:match("^## Turn: 0") then found_turn = true end
    end
    assert.is_true(found_turn, "The ## Turn header must be present in the buffer")

    -- 2. Verify foldmethod is expr on the window
    local win = vim.fn.getwininfo(vim.fn.bufwinid(bufnr))[1].winid
    local foldmethod = vim.api.nvim_get_option_value("foldmethod", { win = win })
    assert.are.equals("expr", foldmethod, "Window should use foldmethod=expr")

    -- 3. Verify extmarks (highlights)
    local extmarks = vim.api.nvim_buf_get_extmarks(bufnr, -1, 0, -1, { details = true })
    local found_turn_hl = false
    for _, em in ipairs(extmarks) do
      if em[4].line_hl_group == "RummyTurnHeader" then found_turn_hl = true end
    end
    assert.is_true(found_turn_hl, "Extmark for Turn header background must be present")
  end)
end)
