local rummy = require("rummy")
local client = require("rummy.client")
local run_tab = require("rummy.run_tab")

describe("rummy.nvim full chain integration", function()
  before_each(function()
    rummy.setup()
  end)

  it("run/state notification appends to waterfall", function()
    -- Open a run tab. Buffer-per-run: tab membership provides alias
    -- resolution; no global current_run needed.
    run_tab.open("chain_test", "test_model")

    -- Simulate a run/state notification
    client._test_handle_notification({
      method = "run/state",
      params = {
        run = "chain_test",
        turn = 1,
        status = 200,
        summary = "Chain test passed",
        history = {
          { tool = "prompt", path = "prompt://1", status = 200, body = "Test prompt", turn = 1 },
          { tool = "update", path = "update://done_1", status = 200, body = "Chain test passed", turn = 1 },
        },
        telemetry = { prompt_tokens = 100, completion_tokens = 50 },
      },
    })

    -- Verify waterfall has the entries
    local buf = require("rummy.run_tab").get_waterfall_buf("chain_test")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local text = table.concat(lines, "\n")
    assert.is_not_nil(text:match("Test prompt"), "Waterfall should contain the user prompt")
    assert.is_not_nil(text:match("Chain test passed"), "Waterfall should contain the summary")

    run_tab.close("chain_test")
  end)
end)
