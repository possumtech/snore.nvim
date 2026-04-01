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

  it("renders run detail with context sections", function()
    ui.render_run_state("struct-1", {
      run = "struct-1",
      turn = 1,
      status = "completed",
      summary = "Fixed it.",
      history = {
        { tool = "read", target = "main.lua", status = "done", value = "", path = "read://1" },
      },
      proposed = {},
      telemetry = {
        modelAlias = "xpro",
        prompt_tokens = 100,
        completion_tokens = 50,
      },
    })

    local text = get_buffer_text()
    assert.is_not_nil(text:match("Fixed it"), "Summary content missing")
    assert.is_not_nil(text:match("─── context"), "context section missing")
    assert.is_not_nil(text:match("──── telemetry"), "telemetry subsection missing")
    assert.is_not_nil(text:match("──── history"), "history subsection missing")
  end)

  it("does not render empty sections", function()
    ui.render_run_state("struct-2", {
      run = "struct-2",
      turn = 1,
      status = "running",
      summary = nil,
      history = {},
      proposed = {},
      telemetry = nil,
    })

    local text = get_buffer_text()
    -- No telemetry or history when empty
    assert.is_nil(text:match("──── telemetry"), "telemetry should not exist when nil")
    assert.is_nil(text:match("──── history"), "history should not exist when empty")
  end)
end)
