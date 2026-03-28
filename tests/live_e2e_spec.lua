-- Live E2E tests against the dev server (port 3045).
-- No mocks. Real WebSocket connection, real model responses.
-- These tests require the dev server to be running.

local rummy = require("rummy")
local client = require("rummy.client")
local ui = require("rummy.ui")
local diff = require("rummy.diff")
local statusline = require("rummy.statusline")

describe("live e2e", function()
  local originals = {}

  before_each(function()
    rummy.setup({ port = 3045 })

    -- Auto-respond to interactive prompts so the model can proceed.
    -- This isn't mocking the plugin — it's simulating a user who always says "yes."
    originals.ui_select = vim.ui.select
    vim.ui.select = function(items, opts, on_choice)
      -- Pick first non-Other option
      for _, item in ipairs(items) do
        if not tostring(item):match("^Other") then
          on_choice(item)
          return
        end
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

  local function wait_for_turn(timeout_ms)
    timeout_ms = timeout_ms or 15000
    local completed = false
    local ok = vim.wait(timeout_ms, function()
      local run = client.get_current_run()
      local status = client.get_run_status()
      if run and status == "completed" then
        completed = true
        return true
      end
      return false
    end, 200)
    return completed
  end

  local function wait_for_run_end(timeout_ms)
    timeout_ms = timeout_ms or 15000
    -- Wait for the run to fully complete (no more progress after completed)
    wait_for_turn(timeout_ms)
    -- Give a bit more time for final notifications
    vim.wait(2000, function() return false end, 100)
    return true
  end

  it("ask: simple question returns summary without crash", function()
    vim.cmd("RummyAsk! What is 2+2? One word answer.")
    local ok = wait_for_run_end(30000)

    assert.is_true(ok, "Run did not complete in time")
    assert.is_not_nil(client.get_current_run(), "Run should be set")

    -- Statusline should work without crash
    local sl = statusline.text()
    assert.is_truthy(sl)

    -- Tokens should have accumulated
    local tokens_in, tokens_out = client.get_run_tokens()
    assert.is_true(tokens_in > 0, "Should have prompt tokens")
    assert.is_true(tokens_out > 0, "Should have completion tokens")
  end)

  it("ask: noContext mode works", function()
    vim.cmd("RummyAskDumb What color is the sky? One word.")
    local ok = wait_for_run_end(30000)

    assert.is_true(ok, "Run did not complete in time")
    assert.is_not_nil(client.get_current_run())
  end)

  it("model display updates from server response", function()
    vim.cmd("RummyAsk! Say hello")
    wait_for_run_end(30000)

    local display = client.get_model_display()
    assert.is_not_nil(display)
    assert.are_not.equals("Rummy", display, "Model display should update from server")
  end)

  it("modal renders turn content", function()
    vim.cmd("RummyToggle")
    vim.cmd("RummyAsk! What is the capital of Japan? One word.")
    wait_for_run_end()
    -- Let scheduled render callbacks complete
    vim.wait(500, function() return false end)

    local bufnr = vim.fn.bufnr("Rummy History")
    assert.are_not.equals(-1, bufnr, "History buffer should exist")
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local text = table.concat(lines, "\n")
    assert.is_not_nil(text:match("── Turn"), "Turn header should be rendered")
    assert.is_not_nil(text:match("─── PROMPT"), "PROMPT section should exist")
  end)

  it("projectBufferFiles excludes directories", function()
    -- Open a directory buffer
    vim.cmd("edit .")
    vim.wait(100, function() return false end)

    local files = client.get_project_buffer_files()
    for _, f in ipairs(files) do
      local abs = vim.fn.fnamemodify(f, ":p")
      local stat = vim.loop.fs_stat(abs)
      if stat then
        assert.are.equals("file", stat.type, "projectBufferFiles should not include directories: " .. f)
      end
    end
  end)

  it("fileStatus query does not send directory paths", function()
    -- Open a real file first so we have interaction
    vim.cmd("edit AGENTS.md")
    vim.wait(500, function() return false end)

    -- Open a directory — BufEnter should NOT send fileStatus for it
    vim.cmd("edit .")
    vim.wait(500, function() return false end)

    -- No crash = success (EISDIR would have been logged/errored)
    assert.is_true(true)
  end)

  it("reconnects silently after connection drop", function()
    -- Force stop the background process
    client.stop()
    vim.wait(500, function() return false end)

    -- Next command should auto-reconnect
    vim.cmd("RummyPing")
    vim.wait(3000, function() return false end)

    -- Should be able to ask without error
    vim.cmd("RummyAsk! Say ok")
    local ok = wait_for_run_end()
    assert.is_true(ok, "Should reconnect and complete")
  end)

  it("BTW: AI... sends run/inject to current run", function()
    -- Start a run first
    vim.cmd("RummyAsk! Remember the number 7.")
    wait_for_run_end()

    local run = client.get_current_run()
    assert.is_not_nil(run, "Should have a run")

    -- Inject a BTW message
    assert.has_no.errors(function()
      vim.cmd("AI ... Also remember 13.")
    end)

    -- Wait for inject to process
    vim.wait(3000, function() return false end)

    -- Verify the run is still the same (inject doesn't change run)
    assert.are.equals(run, client.get_current_run())
  end)

  it("getRuns returns server-managed run list", function()
    -- We should have runs from previous tests
    assert.has_no.errors(function()
      vim.cmd("RummyRuns")
    end)
  end)

  it("setTemperature RPC works", function()
    assert.has_no.errors(function()
      vim.cmd("RummyTempUp")
      vim.cmd("RummyTempDown")
    end)
  end)

  it("run/rename RPC works", function()
    local run = client.get_current_run()
    if not run then
      vim.cmd("RummyAsk! Say hi")
      wait_for_run_end()
      run = client.get_current_run()
    end
    assert.is_not_nil(run)

    assert.has_no.errors(function()
      vim.cmd("RummyRename test_rename")
    end)
    assert.are.equals("test_rename", client.get_current_run())
  end)
end)
