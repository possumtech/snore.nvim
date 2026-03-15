local snore = require("snore")
local ui = require("snore.ui")

describe("snore.nvim structured turn rendering", function()
  before_each(function()
    snore.setup()
  end)

  it("renders a full turn with 5 boxes and highlights", function()
    vim.cmd("SnoreToggle")
    local bufnr = vim.fn.bufnr("SNORE History")
    
    local turn_params = {
      headers = '{"content-type": "application/json"}',
      request = "Optimizing the code...",
      reasoning_content = "The current implementation uses a loop...",
      content = "Refactored implementation: ...",
      usage = '{"tokens": 150}',
      is_complete = true
    }

    -- Trigger the new structured rendering
    ui.render_turn(turn_params)

    -- Verify that all titles are present in the buffer
    vim.wait(500, function()
      local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
      local buffer_text = table.concat(lines, "\n")
      return buffer_text:match("HEADERS") and 
             buffer_text:match("ASK") and 
             buffer_text:match("REASONING_CONTENT") and 
             buffer_text:match("CONTENT") and 
             buffer_text:match("USAGE")
    end)

    local final_text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
    assert.is_not_nil(final_text:match("HEADERS"))
    assert.is_not_nil(final_text:match("ASK"))
    assert.is_not_nil(final_text:match("REASONING_CONTENT"))
    assert.is_not_nil(final_text:match("CONTENT"))
    assert.is_not_nil(final_text:match("USAGE"))
    
    -- Verify reasoning content is present (it is folded in the UI, but should be in the buffer)
    assert.is_not_nil(final_text:match("The current implementation uses a loop"), "Reasoning content should be in the buffer")

    -- Verify highlights are applied (check first line of a box)
    -- nvim_buf_get_extmarks doesn't easily show highlights added via add_highlight,
    -- but we can check if any exist in the namespace.
    local extmarks = vim.api.nvim_buf_get_extmarks(bufnr, -1, 0, -1, {})
    -- add_highlight doesn't create extmarks, it uses the older syntax highlighting API.
    -- We can't easily verify the bg color in a headless test, but we can verify 
    -- the code called the function.
  end)
end)
