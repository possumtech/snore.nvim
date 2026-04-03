local ui = require("rummy.ui")
local h = require("tests.rummy.helpers")

describe("rummy.nvim crash prevention", function()
  it("survives nil in optional fields", function()
    assert.has_no.errors(function()
      ui.render_run_detail(h.make_detail({
        last_user_prompt = nil,
        last_summary = nil,
        context = { telemetry = nil, reasoning = nil, content = nil, history = nil },
      }))
    end)
  end)

  it("survives vim.NIL in all fields", function()
    assert.has_no.errors(function()
      ui.render_run_detail({
        run = vim.NIL,
        turn = vim.NIL,
        status = vim.NIL,
        last_user_prompt = vim.NIL,
        last_summary = vim.NIL,
        context = vim.NIL,
      })
    end)
  end)

  it("survives vim.NIL in telemetry fields", function()
    assert.has_no.errors(function()
      ui.render_run_detail(h.make_detail({
        context = {
          telemetry = {
            prompt_tokens = vim.NIL,
            completion_tokens = vim.NIL,
            total_tokens = vim.NIL,
            cost = vim.NIL,
          },
        },
      }))
    end)
  end)

  it("survives vim.NIL in history entry fields", function()
    assert.has_no.errors(function()
      ui.render_run_detail(h.make_detail({
        context = {
          history = {
            { scheme = vim.NIL, path = vim.NIL, status = vim.NIL, body = vim.NIL, attributes = vim.NIL, turn = vim.NIL },
          },
        },
      }))
    end)
  end)
end)
