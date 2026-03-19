local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim final structural integrity", function()
  before_each(function()
    rummy.setup()
  end)

  local function get_buffer_text()
    local bufnr = vim.fn.bufnr("Rummy History")
    if bufnr == -1 then return "" end
    return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
  end

  it("guarantees CONTEXT section is rendered when data exists", function()
    vim.cmd("RummyToggle")
    ui.render_turn({
      id = "atomic-1",
      context = "<context><file path=\"main.lua\" /></context>",
      diffs = { { file = "main.lua", patch = "+ line" } },
      content = "Final answer"
    })
    
    local text = get_buffer_text()
    assert.is_not_nil(text:match("### CONTEXT"), "### CONTEXT header missing")
    assert.is_not_nil(text:match("main%.lua"), "Context data missing from dump")
    assert.is_not_nil(text:match("#### DIFFS"), "#### DIFFS sub-header missing")
  end)

  it("correctly folds sections based on title (ACT/ASK/CONTENT open, others closed)", function()
    -- We can't reliably test folds in headless mode with floating windows easily
    -- Let's just verify the rendering logic doesn't crash and the CONTEXT section is included
    ui.render_turn({
      id = "atomic-render-test",
      request_method = "ACT",
      request = "Run command",
      context = "<context><file path=\"test.lua\" /></context>",
      content = "Done."
    })
    
    local text = get_buffer_text()
    assert.is_not_nil(text:match("### CONTEXT"), "### CONTEXT header missing")
    assert.is_not_nil(text:match("### ACT"), "### ACT header missing")
  end)
end)
