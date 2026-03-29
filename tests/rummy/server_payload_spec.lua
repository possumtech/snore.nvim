local rummy = require("rummy")
local ui = require("rummy.ui")
local client = require("rummy.client")

describe("server payload handling", function()
  before_each(function()
    rummy.setup({ port = 3045 })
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
        temperature = 0.7,
        context_size = 32768,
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

  it("renders a state where all optional fields are null", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-null", make_state({
        summary = vim.NIL,
        history = vim.NIL,
        unknowns = vim.NIL,
        proposed = vim.NIL,
        telemetry = vim.NIL,
      }))
    end)
  end)

  it("renders a state with summary", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-summary", make_state({
        summary = "The answer is 42.",
      }))
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_not_nil(text:match("The answer is 42"))
  end)

  it("renders a state with unknowns list", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-unknowns", make_state({
        unknowns = { "What is the config format?", "Where is the entry point?" },
      }))
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_not_nil(text:match("config format"))
  end)

  it("renders a state with history entries", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-history", make_state({
        history = {
          { tool = "read", target = "AGENTS.md", status = "done", value = "" },
          { tool = "edit", target = "main.lua", status = "pending", value = "" },
        },
      }))
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_not_nil(text:match("AGENTS.md"))
  end)

  it("statusline does not crash with all-null state data", function()
    ui.render_run_state("run-statusline", make_state({
      summary = vim.NIL,
      telemetry = vim.NIL,
    }))
    assert.has_no.errors(function()
      require("rummy.statusline").text()
    end)
  end)

  it("statusline shows run name after render", function()
    client.set_current_run("ccp_1")
    ui.render_run_state("ccp_1", make_state({ run = "ccp_1" }))
    local sl = require("rummy.statusline").text()
    assert.is_not_nil(sl:match("ccp_1"))
  end)

  it("handles embedded newlines in summary", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-newlines", make_state({
        summary = "done\nwith newline\r\nand crlf",
      }))
    end)
  end)

  it("handles vim.NIL in telemetry fields", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-tel-nil", make_state({
        telemetry = {
          modelAlias = vim.NIL,
          model = vim.NIL,
          prompt_tokens = vim.NIL,
          completion_tokens = vim.NIL,
          cost = vim.NIL,
        },
      }))
    end)
  end)

  it("handles empty history and unknowns arrays", function()
    assert.has_no.errors(function()
      ui.render_run_state("run-empty-arrays", make_state({
        history = {},
        unknowns = {},
      }))
    end)
  end)
end)
