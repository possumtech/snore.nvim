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

  it("renders promoted sections (SUMMARY, UNKNOWNS) and PACKETS with TELEMETRY", function()
    ui.render_run_state("struct-1", {
      run = "struct-1",
      turn = 1,
      status = "completed",
      summary = "Fixed it.",
      unknowns = { "What is the config format?" },
      history = {
        { tool = "read", target = "main.lua", status = "done", value = "" },
      },
      proposed = {},
      telemetry = {
        modelAlias = "xpro",
        prompt_tokens = 100,
        completion_tokens = 50,
      },
    })

    local text = get_buffer_text()
    assert.is_not_nil(text:match("─── SUMMARY"), "SUMMARY section missing")
    assert.is_not_nil(text:match("Fixed it"), "Summary content missing")
    assert.is_not_nil(text:match("─── UNKNOWNS"), "UNKNOWNS section missing")
    assert.is_not_nil(text:match("─── PACKETS"), "PACKETS section missing")
    assert.is_not_nil(text:match("──── TELEMETRY"), "TELEMETRY packet missing")
  end)

  it("does not render empty sections", function()
    ui.render_run_state("struct-2", {
      run = "struct-2",
      turn = 1,
      status = "running",
      summary = nil,
      unknowns = {},
      history = {},
      proposed = {},
      telemetry = nil,
    })

    local text = get_buffer_text()
    assert.is_nil(text:match("─── SUMMARY"), "SUMMARY should not exist when nil")
    assert.is_nil(text:match("─── UNKNOWNS"), "UNKNOWNS should not exist when empty")
  end)
end)
