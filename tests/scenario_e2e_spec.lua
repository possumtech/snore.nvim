-- Scenario E2E Tests
-- Runs against the live server (port 3044).
-- Auto-responds to all interactive prompts.
-- Run: make scenarios

local rummy = require("rummy")
local client = require("rummy.client")
local diff = require("rummy.diff")
local statusline = require("rummy.statusline")

describe("scenarios", function()
  local originals = {}
  local resolved = {}
  local select_called = false
  local input_called = false
  local diff_pushed = false

  before_each(function()
    rummy.setup({ port = 3045 })
    resolved = {}
    select_called = false
    input_called = false
    diff_pushed = false

    originals.ui_select = vim.ui.select
    vim.ui.select = function(items, opts, on_choice)
      select_called = true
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
      input_called = true
      on_confirm("yes")
    end

    originals.send = client.send
    client.send = function(method, params, ...)
      -- 2.0.0: proposal resolutions are a `set` with a state transition
      -- on the proposal entry. resolved→accept, cancelled→reject.
      if method == "set" and params and params.state
          and params.path and not params.path:match("^run://") then
        local action_map = { resolved = "accept", cancelled = "reject", failed = "error" }
        local action = action_map[params.state]
        if action then
          table.insert(resolved, {
            path = params.path,
            action = action,
            output = params.body,
          })
        end
      end
      return originals.send(method, params, ...)
    end

    originals.diff_push = diff.push
    diff.push = function(params)
      diff_pushed = true
      originals.diff_push(params)
    end
  end)

  after_each(function()
    vim.ui.select = originals.ui_select
    vim.ui.input = originals.ui_input
    client.send = originals.send
    diff.push = originals.diff_push
    diff.set_yolo(false)
    originals = {}
  end)

  local function wait_for_completed(timeout_ms)
    timeout_ms = timeout_ms or 30000
    return vim.wait(timeout_ms, function()
      local run = vim.b.rummy_run
      if not run then return false end
      return client.get_run_status(run) == 200
    end, 200)
  end

  -- S1: Simple Ask
  it("S1: ask returns summary and telemetry", function()
    vim.cmd("RummyAsk! What is 2+2? One word answer.")
    assert.is_true(wait_for_completed(), "Run should complete")

    local run = vim.b.rummy_run
    assert.is_not_nil(run)
    assert.is_not_nil(client.get_run_status_text(run))

    local tokens_in, tokens_out = client.get_run_tokens(run)
    assert.is_true(tokens_in > 0, "Should have prompt tokens")
    assert.is_true(tokens_out > 0, "Should have completion tokens")

    statusline.mark_dirty()
    local sl = statusline.text()
    assert.is_truthy(sl)
    assert.is_not_nil(sl:match("↓"))

    assert.are.equals(0, #resolved)
    assert.is_false(diff_pushed)
  end)

  -- S2: Act with Edit (Accept via yolo)
  it("S2: act produces proposed edit, yolo auto-accepts", function()
    diff.set_yolo(true)
    vim.cmd("RummyAct! Add exactly one line to the end of AGENTS.md: # s2-marker")
    wait_for_completed(45000)

    if diff_pushed then
      assert.is_true(#resolved > 0, "Should have resolved at least one finding")
      assert.are.equals("accept", resolved[1].action)
    else
      print("  NOTE: model did not propose edits")
    end
  end)

  -- S3: Act with Edit (Reject)
  it("S3: rejected edit sends reject resolution", function()
    diff.push = function(params)
      diff_pushed = true
      -- 2.0.0: reject is a set state=cancelled on the proposal entry.
      client.send("set", {
        run = params.run or vim.b.rummy_run,
        path = params.key,
        state = "cancelled",
      })
    end

    vim.cmd("RummyAct! Add a line to AGENTS.md: # s3-marker")
    wait_for_completed(45000)

    if diff_pushed then
      local found_reject = false
      for _, res in ipairs(resolved) do
        if res.action == "reject" then found_reject = true end
      end
      assert.is_true(found_reject, "Should have sent a reject resolution")
    else
      print("  NOTE: model did not propose edits")
    end
  end)

  -- S4: Null Patch auto-reject
  it("S4: null patch auto-rejects", function()
    diff.push = originals.diff_push

    diff.push({
      key = "set://null-test",
      tool = "set",
      file = "nonexistent.lua",
      patch = nil,
      run = "null-test-run",
    })

    assert.is_true(#resolved > 0, "Should have resolved")
    assert.are.equals("set://null-test", resolved[1].path)
    assert.are.equals("reject", resolved[1].action)
  end)

  -- S5: Multi-Turn Continuation
  it("S5: second ask continues same run", function()
    vim.cmd("RummyAsk! Remember the number 42.")
    assert.is_true(wait_for_completed(), "First ask should complete")

    local first_run = vim.b.rummy_run
    local tokens_after_first, _ = client.get_run_tokens(first_run)

    vim.cmd("RummyAsk What number did I ask you to remember?")
    assert.is_true(wait_for_completed(), "Second ask should complete")
    vim.wait(1000, function() return false end)

    assert.are.equals(first_run, vim.b.rummy_run, "Same run")
    local tokens_after_second, _ = client.get_run_tokens(first_run)
    assert.is_true(tokens_after_second >= tokens_after_first, "Tokens should not decrease")
  end)

  -- S6: Yolo Mode
  it("S6: yolo auto-accepts without prompting", function()
    diff.set_yolo(true)
    input_called = false
    select_called = false

    vim.cmd("RummyAct! Add a comment '# yolo s6' to the end of AGENTS.md")
    wait_for_completed(45000)

    assert.is_not_nil(vim.b.rummy_run)
    for _, res in ipairs(resolved) do
      assert.are.equals("accept", res.action, "Yolo should only produce accept")
    end
  end)

  -- S7: Run Rename
  it("S7: run/rename works", function()
    vim.cmd("RummyAsk! Say hello")
    assert.is_true(wait_for_completed())

    local run = vim.b.rummy_run
    assert.is_not_nil(run)

    vim.cmd("RummyRename scenario_test")
    vim.wait(2000, function() return vim.b.rummy_run == "scenario_test" end, 100)
    assert.are.equals("scenario_test", vim.b.rummy_run)
  end)
end)
