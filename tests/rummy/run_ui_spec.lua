local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim ui/run rendering", function()
  before_each(function()
    rummy.setup()
  end)

  local function make_state(overrides)
    local state = {
      run = "test_run",
      turn = 0,
      status = "running",
      summary = nil,
      history = {},
      unknowns = {},
      proposed = {},
      telemetry = {
        modelAlias = "xpro",
        model = "test-model",
        prompt_tokens = 100,
        completion_tokens = 50,
      },
    }
    if overrides then
      for k, v in pairs(overrides) do state[k] = v end
    end
    return state
  end

  it("renders a state with correct header and extmarks", function()
    vim.cmd("RummyToggle")

    ui.render_run_state("run-123", make_state({
      turn = 0,
      summary = "Assistant response",
    }))
    local bufnr = vim.fn.bufnr("Rummy History")

    -- 1. Verify turn header exists
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local found_turn = false
    for _, l in ipairs(lines) do
      if l:match("^── run%-123") then found_turn = true end
    end
    assert.is_true(found_turn, "The ── header must be present in the buffer")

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

  it("does not crash when rendering multiple states", function()
    vim.cmd("RummyToggle")

    for i = 0, 2 do
      assert.has_no.errors(function()
        ui.render_run_state("run-multi", make_state({
          turn = i,
          summary = "Summary " .. i,
          history = {
            { tool = "read", target = "file" .. i .. ".lua", status = "done", value = "" },
          },
        }))
      end)
    end

    local bufnr = vim.fn.bufnr("Rummy History")
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local text = table.concat(lines, "\n")
    -- render_run_state replaces content each time, so only last turn visible
    assert.is_not_nil(text:match("── run%-multi"), "Turn header should be rendered")
  end)

  it("does not crash when rendering a state without the modal open", function()
    -- No RummyToggle — modal not open
    assert.has_no.errors(function()
      ui.render_run_state("run-no-modal", make_state({
        summary = "Done",
      }))
    end)
  end)
end)
