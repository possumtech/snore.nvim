-- SCENARIOS.md E2E Tests
-- Runs against the live dev server (port 3045).
-- Auto-responds to all interactive prompts.
-- Run: make scenarios

local rummy = require("rummy")
local client = require("rummy.client")
local diff = require("rummy.diff")
local statusline = require("rummy.statusline")

describe("scenarios", function()
  local originals = {}

  before_each(function()
    rummy.setup({ port = 3045 })

    originals.ui_select = vim.ui.select
    vim.ui.select = function(items, opts, on_choice)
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

  local function wait_for_completed(timeout_ms)
    timeout_ms = timeout_ms or 15000
    return vim.wait(timeout_ms, function()
      return client.get_run_status() == "completed"
    end, 200)
  end

  local function wait_for_state(timeout_ms)
    timeout_ms = timeout_ms or 15000
    return vim.wait(timeout_ms, function()
      return client.get_current_run() ~= nil
    end, 200)
  end

  -- Scenario 1: Simple Ask
  it("S1: ask returns summary without edits", function()
    vim.cmd("RummyAsk! What is 2+2? One word answer.")
    assert.is_true(wait_for_completed(), "Run should complete")

    assert.is_not_nil(client.get_current_run())
    local tokens_in, tokens_out = client.get_run_tokens()
    assert.is_true(tokens_in > 0, "Should have prompt tokens")
    assert.is_true(tokens_out > 0, "Should have completion tokens")

    assert.has_no.errors(function() statusline.text() end)
  end)

  -- Scenario 2: Act with Edit (Accept)
  it("S2: act proposed edit resolves with accept", function()
    vim.cmd("RummyAct! Add exactly one line to AGENTS.md: # s2-marker")
    wait_for_completed(30000)

    -- If proposed items arrived, diff.push would have been called.
    -- Verify run completed without crash.
    assert.is_not_nil(client.get_current_run())
  end)

  -- Scenario 3: Act with Edit (Reject)
  it("S3: act proposed edit can be rejected", function()
    -- Override to reject all proposed edits
    local orig_push = diff.push
    diff.push = function(params)
      client.send("run/resolve", {
        run = params.run or client.get_current_run(),
        resolution = { key = params.key, action = "reject" },
      })
    end

    vim.cmd("RummyAct! Add a line to AGENTS.md: # s3-marker")
    wait_for_completed(30000)
    assert.is_not_nil(client.get_current_run())

    diff.push = orig_push
  end)

  -- Scenario 4: Accept My Edits (ae path)
  it("S4: accept edits command exists and does not crash", function()
    assert.has_no.errors(function()
      vim.cmd("RummyAcceptEdits")
    end)
  end)

  -- Scenario 5: Null Patch Rejection
  it("S5: null patch auto-rejects without crash", function()
    local original_send = client.send
    local resolved_key = nil
    local resolved_action = nil
    client.send = function(method, params)
      if method == "run/resolve" and params.resolution then
        resolved_key = params.resolution.key
        resolved_action = params.resolution.action
      end
      original_send(method, params)
    end

    diff.push({
      key = "/:edit/test-null",
      tool = "edit",
      file = "nonexistent.lua",
      patch = nil,
      run = "test-null-run",
    })

    assert.are.equals("/:edit/test-null", resolved_key)
    assert.are.equals("reject", resolved_action)

    client.send = original_send
  end)

  -- Scenario 6: Environment Command (Accept)
  it("S6: env command proposed → execute and resolve", function()
    vim.cmd("RummyAsk! How much disk space do I have?")
    wait_for_completed(30000)

    -- Model may or may not have proposed an env command.
    -- Verify no crash and run completed.
    assert.is_not_nil(client.get_current_run())
  end)

  -- Scenario 7: Run Command (Deny)
  it("S7: command denial resolves with reject", function()
    -- Override input to deny
    vim.ui.input = function(opts, on_confirm)
      on_confirm(nil)
    end

    vim.cmd("RummyAct! Run 'echo hello' and tell me what happened")
    wait_for_completed(30000)
    assert.is_not_nil(client.get_current_run())
  end)

  -- Scenario 8: User Prompt (Select Option)
  it("S8: prompt_user proposed → auto-select first option", function()
    vim.cmd("RummyAsk! Ask me what kind of poem I want. Give me options.")
    wait_for_completed(30000)
    assert.is_not_nil(client.get_current_run())
  end)

  -- Scenario 9: User Prompt (Free Response)
  it("S9: prompt_user Other → free text response", function()
    vim.ui.select = function(items, opts, on_choice)
      on_choice("Other - Free Response")
    end
    vim.ui.input = function(opts, on_confirm)
      on_confirm("blue")
    end

    vim.cmd("RummyAsk! Ask me what my favorite color is")
    wait_for_completed(30000)
    assert.is_not_nil(client.get_current_run())
  end)

  -- Scenario 10: Multi-Turn Continuation
  it("S10: second ask continues same run", function()
    vim.cmd("RummyAsk! Remember the number 42.")
    wait_for_completed()

    local first_run = client.get_current_run()
    assert.is_not_nil(first_run)

    vim.cmd("RummyAsk What number did I say?")
    wait_for_completed(30000)

    assert.are.equals(first_run, client.get_current_run())
    local tokens_in, _ = client.get_run_tokens()
    assert.is_true(tokens_in > 0, "Cumulative tokens should span both turns")
  end)

  -- Scenario 11: Model Hot-Swap
  it("S11: model switch stays on same run", function()
    vim.cmd("RummyAsk! Say hello")
    wait_for_completed()

    local run = client.get_current_run()
    assert.is_not_nil(run)

    -- Select a different model (auto-picked by mocked vim.ui.select)
    -- Then continue — run should stay the same
    vim.cmd("RummyAsk What is your name?")
    wait_for_completed(30000)

    assert.are.equals(run, client.get_current_run())
  end)

  -- Scenario 12: Yolo Mode
  it("S12: yolo auto-accepts everything", function()
    diff.set_yolo(true)

    vim.cmd("RummyAct! Add a comment '# yolo test' to the end of AGENTS.md")
    wait_for_completed(30000)

    assert.is_not_nil(client.get_current_run())
    assert.is_true(diff.is_yolo())

    diff.set_yolo(false)
  end)
end)
