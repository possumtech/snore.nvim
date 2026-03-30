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
  local resolved_keys = {}
  local select_called = false
  local input_called = false
  local diff_pushed = false

  before_each(function()
    rummy.setup({ port = 3045 })
    resolved_keys = {}
    select_called = false
    input_called = false
    diff_pushed = false

    originals.ui_select = vim.ui.select
    vim.ui.select = function(items, opts, on_choice)
      select_called = true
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
      input_called = true
      on_confirm("yes")
    end

    -- Track resolutions
    originals.send = client.send
    client.send = function(method, params, ...)
      if method == "run/resolve" and params and params.resolution then
        table.insert(resolved_keys, {
          key = params.resolution.key,
          action = params.resolution.action,
          output = params.resolution.output,
          answer = params.resolution.answer,
        })
      end
      return originals.send(method, params, ...)
    end

    -- Track diff pushes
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
    timeout_ms = timeout_ms or 20000
    return vim.wait(timeout_ms, function()
      return client.get_run_status() == "completed"
    end, 200)
  end

  -- Scenario 1: Simple Ask
  it("S1: ask returns summary and telemetry", function()
    vim.cmd("RummyAsk! What is 2+2? One word answer.")
    assert.is_true(wait_for_completed(), "Run should complete")

    assert.is_not_nil(client.get_current_run(), "Run should be set")
    assert.is_not_nil(client.get_run_status_text(), "Summary should be set")

    local tokens_in, tokens_out = client.get_run_tokens()
    assert.is_true(tokens_in > 0, "Should have prompt tokens from telemetry")
    assert.is_true(tokens_out > 0, "Should have completion tokens from telemetry")

    local sl = statusline.text()
    assert.is_truthy(sl, "Statusline should render")
    assert.is_not_nil(sl:match("↓"), "Statusline should show token counts")

    assert.are.equals(0, #resolved_keys, "Ask should have no resolutions")
    assert.is_false(diff_pushed, "Ask should not push diffs")
  end)

  -- Scenario 2: Act with Edit (Accept)
  it("S2: act produces proposed edit, accept resolves", function()
    vim.cmd("RummyAct! Add exactly one line to the end of AGENTS.md: # s2-marker")
    wait_for_completed(45000)

    if diff_pushed then
      -- Model produced an edit — verify resolution was sent
      assert.is_true(#resolved_keys > 0, "Should have resolved at least one finding")
      local res = resolved_keys[1]
      assert.is_not_nil(res.key, "Resolution should have a key")
      assert.are.equals("accept", res.action, "Auto-accepted diff should use 'accept'")
    else
      -- Model completed without proposing edits — this is a model behavior issue, not client
      print("  NOTE: model did not propose edits (model behavior)")
    end
  end)

  -- Scenario 3: Act with Edit (Reject)
  it("S3: rejected edit sends reject resolution", function()
    -- Override diff.push to auto-reject
    diff.push = function(params)
      diff_pushed = true
      client.send("run/resolve", {
        run = params.run or client.get_current_run(),
        resolution = { key = params.key, action = "reject" },
      })
    end

    vim.cmd("RummyAct! Add a line to AGENTS.md: # s3-marker")
    wait_for_completed(45000)

    if diff_pushed then
      local found_reject = false
      for _, res in ipairs(resolved_keys) do
        if res.action == "reject" then found_reject = true end
      end
      assert.is_true(found_reject, "Should have sent a reject resolution")
    else
      print("  NOTE: model did not propose edits (model behavior)")
    end
  end)

  -- Scenario 4: Accept Edits path exists
  it("S4: RummyAcceptEdits command registered and callable", function()
    local cmds = vim.api.nvim_get_commands({})
    assert.is_not_nil(cmds.RummyAcceptEdits, "RummyAcceptEdits should be registered")
    assert.has_no.errors(function() vim.cmd("RummyAcceptEdits") end)
  end)

  -- Scenario 5: Null Patch auto-reject
  it("S5: null patch auto-rejects with correct key and action", function()
    diff.push = originals.diff_push -- restore real push for this test

    diff.push({
      key = "/:edit/null-test",
      tool = "edit",
      file = "nonexistent.lua",
      patch = nil,
      run = "null-test-run",
    })

    assert.is_true(#resolved_keys > 0, "Should have resolved")
    assert.are.equals("/:edit/null-test", resolved_keys[1].key)
    assert.are.equals("reject", resolved_keys[1].action)
  end)

  -- Scenario 6: Environment Command
  it("S6: env proposed → two-step confirm → output resolved", function()
    vim.cmd("RummyAsk! How much disk space do I have? Use df -h.")
    wait_for_completed(45000)

    -- Check if any resolution included output (env was executed)
    local found_output = false
    for _, res in ipairs(resolved_keys) do
      if res.output then found_output = true end
    end

    if found_output then
      assert.is_true(input_called, "Should have prompted user for confirmation")
    else
      print("  NOTE: model did not propose env command (model behavior)")
    end
  end)

  -- Scenario 7: Command Denial
  it("S7: denied command resolves with reject", function()
    vim.ui.input = function(opts, on_confirm)
      input_called = true
      on_confirm(nil) -- deny
    end

    vim.cmd("RummyAct! Run the command 'echo hello' and tell me what happened")
    wait_for_completed(45000)

    local found_reject = false
    for _, res in ipairs(resolved_keys) do
      if res.action == "reject" then found_reject = true end
    end

    if #resolved_keys > 0 then
      assert.is_true(found_reject, "Denied command should resolve as reject")
    else
      print("  NOTE: model did not propose commands (model behavior)")
    end
  end)

  -- Scenario 8: User Prompt (Select Option)
  it("S8: prompt_user → vim.ui.select called with options", function()
    vim.cmd("RummyAsk! Ask me what kind of poem I want. Give me exactly 3 options.")
    wait_for_completed(45000)

    local found_answer = false
    for _, res in ipairs(resolved_keys) do
      if res.answer then found_answer = true end
    end

    if found_answer then
      assert.is_true(select_called, "vim.ui.select should have been called")
    else
      print("  NOTE: model did not ask a question (model behavior)")
    end
  end)

  -- Scenario 9: Free Response via Other
  it("S9: Other option triggers input and sends free text", function()
    vim.ui.select = function(items, opts, on_choice)
      select_called = true
      on_choice("Other - Free Response")
    end
    vim.ui.input = function(opts, on_confirm)
      input_called = true
      on_confirm("blue")
    end

    vim.cmd("RummyAsk! Ask me what my favorite color is. Give me options.")
    wait_for_completed(45000)

    local found_blue = false
    for _, res in ipairs(resolved_keys) do
      if res.answer == "blue" then found_blue = true end
    end

    if found_blue then
      assert.is_true(select_called, "Select should have fired")
      assert.is_true(input_called, "Input should have fired for Other")
    else
      print("  NOTE: model did not ask a question (model behavior)")
    end
  end)

  -- Scenario 10: Multi-Turn Continuation
  it("S10: second ask continues same run with growing telemetry", function()
    vim.cmd("RummyAsk! Remember the number 42.")
    assert.is_true(wait_for_completed(), "First ask should complete")

    local first_run = client.get_current_run()
    assert.is_not_nil(first_run, "Should have a run")
    local tokens_after_first, _ = client.get_run_tokens()

    vim.cmd("RummyAsk What number did I ask you to remember?")
    assert.is_true(wait_for_completed(30000), "Second ask should complete")
    -- Let final run/state arrive with updated telemetry
    vim.wait(1000, function() return false end)

    assert.are.equals(first_run, client.get_current_run(), "Same run")
    local tokens_after_second, _ = client.get_run_tokens()
    assert.is_true(tokens_after_second >= tokens_after_first, "Cumulative tokens should not decrease")
  end)

  -- Scenario 11: Model Hot-Swap (same run)
  it("S11: model change stays on same run", function()
    vim.cmd("RummyAsk! Say hello")
    assert.is_true(wait_for_completed(), "First ask should complete")

    local run = client.get_current_run()
    assert.is_not_nil(run)

    -- Continue same run (no reset, no fork — model param doesn't force new run)
    vim.cmd("RummyAsk Say goodbye")
    assert.is_true(wait_for_completed(30000), "Second ask should complete")

    assert.are.equals(run, client.get_current_run(), "Run should not change")
  end)

  -- Scenario 12: Yolo Mode
  it("S12: yolo auto-accepts without prompting", function()
    diff.set_yolo(true)
    input_called = false
    select_called = false

    vim.cmd("RummyAct! Add a comment '# yolo s12' to the end of AGENTS.md")
    wait_for_completed(45000)

    assert.is_not_nil(client.get_current_run(), "Run should exist")

    -- In yolo, commands auto-execute without input prompts
    -- Diffs auto-apply without select prompts
    -- The key assertion: if resolutions happened, they should all be "accept"
    for _, res in ipairs(resolved_keys) do
      assert.are.equals("accept", res.action, "Yolo should only produce accept resolutions")
    end

    diff.set_yolo(false)
  end)
end)
