local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim structured state rendering", function()
  before_each(function()
    rummy.setup()
  end)

  local function make_state(overrides)
    local state = {
      run = "test_run",
      turn = 1,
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
        total_tokens = 150,
        cost = 0.001,
      },
    }
    if overrides then
      for k, v in pairs(overrides) do state[k] = v end
    end
    return state
  end

  it("renders a full state with summary and history", function()
    vim.cmd("RummyToggle")
    local bufnr = vim.fn.bufnr("Rummy History")

    ui.render_run_state("run-full", make_state({
      summary = "Concise summary",
      history = {
        { tool = "read", target = "AGENTS.md", status = "done", value = "" },
      },
      unknowns = { "What is the config format?" },
    }))

    local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
    assert.is_not_nil(text:match("── run%-full"), "Turn header missing")
    assert.is_not_nil(text:match("─── SUMMARY"), "Summary section missing")
    assert.is_not_nil(text:match("Concise summary"), "Summary content missing")
    assert.is_not_nil(text:match("─── UNKNOWNS"), "Unknowns section missing")
    assert.is_not_nil(text:match("─── PACKETS"), "Packets section missing")
  end)

  it("renders a render_turn call with the new state shape", function()
    local bufnr = vim.fn.bufnr("Rummy History")

    ui.render_run_state("role-run", make_state({
      run = "role-run",
      turn = 5,
      summary = "Concise summary",
      history = {
        { tool = "read", target = "AGENTS.md", status = "done", value = "" },
      },
      telemetry = {
        modelAlias = "xpro",
        prompt_tokens = 100,
        completion_tokens = 50,
      },
    }))

    local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
    assert.is_not_nil(text:match("── role%-run"), "Turn header missing")
    assert.is_not_nil(text:match("─── SUMMARY"), "Summary section missing")
    assert.is_not_nil(text:match("Concise summary"), "Summary content missing")
    assert.is_not_nil(text:match("─── PACKETS"), "Packets section missing")
  end)
end)
