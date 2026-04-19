-- Live E2E tests against the server.
-- No mocks (except vim.ui for auto-response). Real connection, real model.
-- Requires the Rummy server to be running on port 3044.

local rummy = require("rummy")
local client = require("rummy.client")
local statusline = require("rummy.statusline")

describe("live e2e", function()
  local originals = {}

  before_each(function()
    rummy.setup({ port = 3045 })

    -- Reset run state between tests. Buffer-per-run: only the buffer-
    -- local association needs to clear; no global "current run" exists.
    vim.b.rummy_run = nil
    require("rummy.run_tab").close_all()

    originals.ui_select = vim.ui.select
    vim.ui.select = function(items, opts, on_choice)
      -- Prefer fast models for e2e
      for _, item in ipairs(items) do
        if tostring(item):match("gfast") then on_choice(item); return end
      end
      for _, item in ipairs(items) do
        if tostring(item):match("grok") then on_choice(item); return end
      end
      for _, item in ipairs(items) do
        if not tostring(item):match("^Other") then on_choice(item); return end
      end
      on_choice(items[1])
    end

    originals.ui_input = vim.ui.input
    vim.ui.input = function(opts, on_confirm)
      on_confirm("yes")
    end
  end)

  after_each(function()
    vim.ui.select = originals.ui_select
    vim.ui.input = originals.ui_input
    originals = {}
  end)

  -- Buffer-per-run: the buffer the test is running in owns its run.
  -- capture_alias_if_new attaches the alias to vim.b.rummy_run when
  -- the anonymous `set run://` response comes back.
  local function wait_for_run(timeout_ms)
    timeout_ms = timeout_ms or 10000
    vim.wait(timeout_ms, function() return vim.b.rummy_run ~= nil end, 100)
    return vim.b.rummy_run
  end

  local function wait_for_status(target, timeout_ms)
    timeout_ms = timeout_ms or 30000
    local state = require("rummy.state")
    return vim.wait(timeout_ms, function()
      local run = vim.b.rummy_run
      if not run then return false end
      return state.get_run_status(run) == target
    end, 200)
  end

  it("ask: simple question completes with tokens", function()
    vim.cmd("RummyAsk! What is 2+2? One word answer.")
    local run = wait_for_run()
    assert.is_not_nil(run, "Run should be created")

    local state = require("rummy.state")
    local ok = wait_for_status(200, 30000)
    assert.is_true(ok, "Run did not complete (status: " .. tostring(state.get_run_status(run)) .. ")")

    -- Wait for final telemetry notification to be processed
    vim.wait(2000, function()
      local t_in = state.get_run_tokens(run)
      return t_in > 0
    end, 100)

    local tokens_in, tokens_out = state.get_run_tokens(run)
    assert.is_true(tokens_in > 0, "Should have prompt tokens")
    assert.is_true(tokens_out > 0, "Should have completion tokens")
  end)

  it("ask: noRepo mode works", function()
    vim.cmd("RummyAskDumb What color is the sky? One word.")
    local run = wait_for_run()
    assert.is_not_nil(run, "Run should be created")

    local ok = wait_for_status(200, 60000)
    assert.is_true(ok, "Run did not complete")
  end)

  it("model display updates from server", function()
    vim.cmd("RummyAskDumb Say hello")
    local run = wait_for_run()
    wait_for_status(200, 60000)

    local state = require("rummy.state")
    local display = state.get_model_display(run)
    assert.is_not_nil(display)
    assert.are_not.equals("Rummy", display)
  end)

  it("waterfall renders run history", function()
    vim.cmd("RummyAsk! What is 2+2? One word.")
    local run = wait_for_run()
    assert.is_not_nil(run, "Run should be created")
    local ok = wait_for_status(200, 60000)
    assert.is_true(ok, "Run should complete")

    local run_tab = require("rummy.run_tab")
    -- Tab may be created async by startRun callback — wait for it
    vim.wait(5000, function() return run_tab.has_tab(run) end, 100)
    assert.is_true(run_tab.has_tab(run), "Run tab should exist for " .. tostring(run))

    local buf = run_tab.get_waterfall_buf(run)
    assert.is_not_nil(buf, "Waterfall buffer should exist")

    vim.wait(3000, function()
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      return #lines > 1
    end, 100)

    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert.is_true(#lines > 1, "Waterfall should have content")
    local text = table.concat(lines, "\n")
    assert.is_not_nil(text:match("<run "), "Should have run tag")
  end)

  it("BufEnter sends getEntries without crash", function()
    vim.cmd("edit AGENTS.md")
    vim.wait(500, function() return false end)
    vim.cmd("edit .")
    vim.wait(500, function() return false end)
    assert.is_true(true)
  end)

  it("reconnects after connection drop", function()
    client.stop()
    vim.b.rummy_run = nil
    vim.wait(500, function() return false end)

    vim.cmd("RummyPing")
    vim.wait(3000, function() return false end)

    -- Fresh run after reconnect
    vim.cmd("RummyAsk! Say ok")
    local ok = wait_for_status(200, 30000)
    assert.is_true(ok, "Should reconnect and complete")
  end)

  it("run/inject works on this buffer's run", function()
    -- Create a run first
    vim.cmd("RummyAsk! Say ok")
    wait_for_status(200, 30000)
    local run = vim.b.rummy_run
    assert.is_not_nil(run)

    assert.has_no.errors(function()
      vim.cmd("AI ... Also remember 13.")
    end)
    -- Inject goes to this buffer's run; association doesn't change.
    assert.are.equals(run, vim.b.rummy_run)
  end)

  it("getRuns returns run list", function()
    assert.has_no.errors(function()
      vim.cmd("RummyRuns")
    end)
  end)

  it("run/rename works", function()
    vim.cmd("RummyAsk! Say ok")
    wait_for_status(200, 30000)
    local run = vim.b.rummy_run
    assert.is_not_nil(run)

    local new_name = "e2e_" .. os.time()
    assert.has_no.errors(function()
      vim.cmd("RummyRename " .. new_name)
    end)
    -- After rename completes, this buffer's association should update.
    vim.wait(2000, function() return vim.b.rummy_run == new_name end, 100)
    assert.are.equals(new_name, vim.b.rummy_run)
  end)
end)
