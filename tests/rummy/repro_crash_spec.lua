local ui = require("rummy.ui")

describe("rummy.nvim crash prevention", function()
  it("no longer crashes with vim.NIL in state fields", function()
    local ok, err = pcall(function()
      ui.render_run_state("test-run", {
        run = "test-run",
        turn = 0,
        status = "running",
        summary = vim.NIL,
        history = {},
        unknowns = {},
        proposed = {},
        telemetry = vim.NIL,
      })
    end)

    assert.is_true(ok, "The UI should NOT crash with vim.NIL state fields: " .. tostring(err))
  end)

  it("no longer crashes when top-level fields are null", function()
    local ok, err = pcall(function()
      ui.render_run_state("test-run", {
        run = "test-run",
        turn = vim.NIL,
        status = vim.NIL,
        summary = vim.NIL,
        history = vim.NIL,
        unknowns = vim.NIL,
        proposed = vim.NIL,
        telemetry = vim.NIL,
      })
    end)

    assert.is_true(ok, "The UI should NOT crash with vim.NIL top-level fields: " .. tostring(err))
  end)
end)
