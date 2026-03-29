local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim folding analysis", function()
  before_each(function()
    rummy.setup()
    -- Ensure window is open for fold commands to work
    if not (vim.api.nvim_get_current_win() and vim.api.nvim_win_is_valid(vim.api.nvim_get_current_win())) then
        ui.toggle()
    end
  end)

  it("analyzes folding after multiple states", function()
    -- State for turn 0
    ui.render_run_state("run1", {
      run = "run1",
      turn = 0,
      status = "running",
      summary = "Summary 0",
      history = {
        { tool = "read", target = "file0.lua", status = "done", value = "" },
      },
      unknowns = {},
      proposed = {},
      telemetry = {
        modelAlias = "xpro",
        prompt_tokens = 100,
        completion_tokens = 50,
      },
    })

    -- State for turn 1 (replaces previous)
    ui.render_run_state("run1", {
      run = "run1",
      turn = 1,
      status = "completed",
      summary = "Summary 1",
      history = {
        { tool = "read", target = "file0.lua", status = "done", value = "" },
        { tool = "edit", target = "file1.lua", status = "done", value = "" },
      },
      unknowns = {},
      proposed = {},
      telemetry = {
        modelAlias = "xpro",
        prompt_tokens = 200,
        completion_tokens = 100,
      },
    })

    local bufnr = vim.fn.bufnr("Rummy History")
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

    print("\n--- Buffer Content ---")
    for i, line in ipairs(lines) do
      local fold_level = vim.fn.foldlevel(i)
      local closed = vim.fn.foldclosed(i) ~= -1
      print(string.format("%2d [%d] %s %s", i, fold_level, closed and "C" or "O", line))
    end
    print("--- End Buffer ---\n")
  end)
end)
