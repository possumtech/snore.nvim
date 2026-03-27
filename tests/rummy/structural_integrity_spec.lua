local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim structural integrity", function()
  before_each(function()
    rummy.setup({ port = 3045 })
  end)

  local function get_buffer_text()
    local bufnr = vim.fn.bufnr("Rummy History")
    if bufnr == -1 then return "" end
    return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
  end

  it("renders promoted sections (PROMPT, KNOWN, SUMMARY) and PACKETS", function()
    ui.render_turn({
      id = "struct-1",
      request = "Fix the bug",
      request_method = "PROMPT",
      known = "The bug is in main.lua",
      summary = "Fixed it.",
      content = "Detailed explanation",
    })

    local text = get_buffer_text()
    assert.is_not_nil(text:match("─── PROMPT"), "PROMPT section missing")
    assert.is_not_nil(text:match("Fix the bug"), "Request content missing")
    assert.is_not_nil(text:match("─── KNOWN"), "KNOWN section missing")
    assert.is_not_nil(text:match("─── SUMMARY"), "SUMMARY section missing")
    assert.is_not_nil(text:match("─── PACKETS"), "PACKETS section missing")
    assert.is_not_nil(text:match("──── CONTENT"), "CONTENT packet missing")
  end)

  it("does not render empty sections", function()
    ui.render_turn({
      id = "struct-2",
      request = "Hello",
      request_method = "PROMPT",
    })

    local text = get_buffer_text()
    assert.is_not_nil(text:match("─── PROMPT"), "PROMPT should exist")
    assert.is_nil(text:match("─── KNOWN"), "KNOWN should not exist when empty")
    assert.is_nil(text:match("─── SUMMARY"), "SUMMARY should not exist when empty")
  end)
end)
