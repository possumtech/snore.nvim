local ui = require("rummy.ui")

describe("rummy.nvim soup of errors", function()
  it("survives vim.NIL everywhere in render_run_state", function()
    local state1 = {
      run = vim.NIL,
      turn = vim.NIL,
      status = vim.NIL,
      summary = vim.NIL,
      history = vim.NIL,
      unknowns = vim.NIL,
      proposed = vim.NIL,
      telemetry = vim.NIL,
    }

    local ok, err = pcall(function()
      ui.render_run_state("run-id", state1)
    end)

    if not ok then
      print("\n--- CRASH CAUGHT (all NIL) ---")
      print(err)
    end
    assert.is_true(ok, "Failed on all fields = vim.NIL")

    local state2 = {
      run = "run-id",
      turn = 0,
      status = "running",
      summary = vim.NIL,
      history = {},
      unknowns = {},
      proposed = {},
      telemetry = {
        modelAlias = vim.NIL,
        model = vim.NIL,
        prompt_tokens = vim.NIL,
        completion_tokens = vim.NIL,
        cost = vim.NIL,
      },
    }

    local ok2, err2 = pcall(function()
      ui.render_run_state("run-id", state2)
    end)

    if not ok2 then
      print("\n--- CRASH CAUGHT (telemetry fields NIL) ---")
      print(err2)
    end
    assert.is_true(ok2, "Failed on telemetry fields = vim.NIL")

    local state3 = {
      run = "run-id",
      turn = 0,
      status = "running",
      summary = "ok",
      history = {
        { tool = vim.NIL, target = vim.NIL, status = vim.NIL, value = vim.NIL },
      },
      unknowns = { vim.NIL },
      proposed = {},
      telemetry = {},
    }

    local ok3, err3 = pcall(function()
      ui.render_run_state("run-id", state3)
    end)

    if not ok3 then
      print("\n--- CRASH CAUGHT (history fields NIL) ---")
      print(err3)
    end
    assert.is_true(ok3, "Failed on history/unknowns containing vim.NIL")
  end)
end)
