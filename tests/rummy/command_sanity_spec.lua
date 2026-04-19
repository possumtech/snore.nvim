local client = require("rummy.client")
local diff = require("rummy.diff")

-- Mock state
local sent = {}
local notifications = {}
local originals = {}

local function save(key, val)
  originals[key] = val
end

local function install_mocks()
  sent = {}
  notifications = {}

  save("send", client.send)
  client.send = function(method, params, is_notification, callback)
    table.insert(sent, { method = method, params = params })
    if callback then
      local mock_result = {}
      -- 2.0.0: anonymous-start `set run://` returns the synthesized alias.
      if method == "set" and params and params.path == "run://" then
        mock_result = { alias = (params.attributes and params.attributes.model or "test") .. "_mock_run" }
      end
      callback(mock_result)
    end
  end

  save("init_project", client.init_project)
  client.init_project = function() end

  save("notify", vim.notify)
  vim.notify = function(msg, level)
    table.insert(notifications, { msg = msg, level = level })
  end

  save("ui_select", vim.ui.select)
  vim.ui.select = function(items, opts, on_choice)
    on_choice(items[1])
  end

  save("ui_input", vim.ui.input)
  vim.ui.input = function(opts, on_confirm)
    on_confirm("test-input")
  end

  save("system", vim.fn.system)
  vim.fn.system = function() return "mock output\n" end
end

local function restore_mocks()
  client.send = originals.send
  client.init_project = originals.init_project
  vim.notify = originals.notify
  vim.ui.select = originals.ui_select
  vim.ui.input = originals.ui_input
  vim.fn.system = originals.system
  originals = {}
end

local function last_sent()
  return sent[#sent]
end

describe("command sanity", function()
  before_each(function()
    install_mocks()
    require("rummy.run_tab").close_all()
    -- Buffer-per-run: associate the test buffer with a run so ask/act
    -- paths don't trigger the picker. No global "current" is involved.
    vim.b.rummy_run = "test_run"
    client.set_run_model("test_run", "test_model")
    -- Seed model list so reset/fork can auto-pick via mocked vim.ui.select
    client.get_available_models = function()
      return {{ alias = "test_model", display = "test_model" }}
    end
  end)

  after_each(function()
    restore_mocks()
  end)

  -- Fire-and-forget commands
  describe("fire-and-forget", function()
    it("RummyPing sends ping", function()
      vim.cmd("RummyPing")
      assert.are.equals("ping", last_sent().method)
    end)

    it("RummyDiscover sends discover", function()
      vim.cmd("RummyDiscover")
      assert.are.equals("discover", last_sent().method)
    end)

    it("RummyStop kills background process without RPC", function()
      assert.has_no.errors(function() vim.cmd("RummyStop") end)
      assert.is_not_nil(notifications[#notifications].msg:match("Stopped"))
    end)

    it("RummyFiles sends getEntries", function()
      vim.cmd("RummyFiles")
      assert.are.equals("getEntries", last_sent().method)
    end)

    it("RummyClear resolves run and resets session", function()
      assert.has_no.errors(function() vim.cmd("RummyClear") end)
      -- 2.0.0: cancellation is a set state=cancelled on run://<alias>.
      local found_cancel = false
      for _, s in ipairs(sent) do
        if s.method == "set" and s.params.state == "cancelled"
            and s.params.path and s.params.path:match("^run://") then
          found_cancel = true
        end
      end
      assert.is_true(found_cancel, "Expected set state=cancelled on run://")
      assert.is_not_nil(notifications[#notifications].msg:match("cleared"))
    end)

    it("RummyToggle does not crash", function()
      assert.has_no.errors(function()
        vim.cmd("RummyToggle")
        -- Close it if it opened
        vim.cmd("RummyToggle")
      end)
    end)
  end)

  -- File constraint commands — 2.0.0 uses typed file/* RPCs, project-scoped.
  describe("file constraints", function()
    it("RummyActive sends file/constraint visibility=active", function()
      vim.cmd("RummyActive src/*.lua")
      assert.are.equals("file/constraint", last_sent().method)
      assert.are.equals("src/*.lua", last_sent().params.pattern)
      assert.are.equals("active", last_sent().params.visibility)
    end)

    it("RummyReadOnly sends file/constraint visibility=readonly", function()
      vim.cmd("RummyReadOnly README.md")
      assert.are.equals("file/constraint", last_sent().method)
      assert.are.equals("README.md", last_sent().params.pattern)
      assert.are.equals("readonly", last_sent().params.visibility)
    end)

    it("RummyIgnore sends file/constraint visibility=ignore", function()
      vim.cmd("RummyIgnore .env")
      assert.are.equals("file/constraint", last_sent().method)
      assert.are.equals(".env", last_sent().params.pattern)
      assert.are.equals("ignore", last_sent().params.visibility)
    end)

    it("RummyDrop sends file/drop", function()
      vim.cmd("RummyDrop src/old/**")
      assert.are.equals("file/drop", last_sent().method)
      assert.are.equals("src/old/**", last_sent().params.pattern)
    end)

    it("RummyStatus sends getEntries with run, pattern, scheme", function()
      vim.cmd("RummyStatus init.lua")
      assert.are.equals("getEntries", last_sent().method)
      assert.are.equals("test_run", last_sent().params.run)
      assert.are.equals("file", last_sent().params.scheme)
      assert.is_not_nil(last_sent().params.pattern)
    end)
  end)

  -- Ask/Act variants — 2.0.0 is `set run://<alias>` with mode in attributes.
  local function assert_run_set(mode, opts)
    local msg = last_sent()
    assert.are.equals("set", msg.method)
    assert.is_not_nil(msg.params.path:match("^run://"))
    assert.are.equals(mode, msg.params.attributes.mode)
    if opts and opts.body then
      assert.are.equals(opts.body, msg.params.body)
    end
    if opts and opts.noRepo then
      assert.is_true(msg.params.attributes.noRepo)
    end
    if opts and opts.fork then
      assert.is_true(msg.params.attributes.fork)
    end
  end

  local function assert_has_anonymous_start()
    local found = false
    for _, s in ipairs(sent) do
      if s.method == "set" and s.params.path == "run://" then
        found = true
      end
    end
    assert.is_true(found, "Expected anonymous set run:// (new-run start)")
  end

  describe("ask/act variants", function()
    it("RummyAsk sends set mode=ask with prompt in body", function()
      vim.cmd("RummyAsk hello world")
      assert_run_set("ask", { body = "hello world" })
    end)

    it("RummyAskNew creates new run then sends set mode=ask", function()
      vim.cmd("RummyAskNew hello")
      assert_has_anonymous_start()
      assert_run_set("ask", { body = "hello" })
    end)

    it("RummyAskDumb sends set mode=ask with noRepo", function()
      vim.cmd("RummyAskDumb hello")
      assert_run_set("ask", { noRepo = true })
    end)

    it("RummyAskFork sends set mode=ask with fork", function()
      vim.cmd("RummyAskFork hello")
      assert_run_set("ask", { fork = true })
    end)

    it("RummyAct sends set mode=act with prompt in body", function()
      vim.cmd("RummyAct fix the bug")
      assert_run_set("act", { body = "fix the bug" })
    end)

    it("RummyActNew creates new run then sends set mode=act", function()
      vim.cmd("RummyActNew fix")
      assert_has_anonymous_start()
      assert_run_set("act", { body = "fix" })
    end)

    it("RummyActDumb sends set mode=act with noRepo", function()
      vim.cmd("RummyActDumb fix")
      assert_run_set("act", { noRepo = true })
    end)

    it("RummyActFork sends set mode=act with fork", function()
      vim.cmd("RummyActFork fix")
      assert_run_set("act", { fork = true })
    end)

    it("RummyFork sends set mode=act with fork", function()
      vim.cmd("RummyFork fix")
      assert_run_set("act", { fork = true })
    end)

    it("RummyAsk! sends set mode=ask with noRepo via bang", function()
      vim.cmd("RummyAsk! hello")
      assert_run_set("ask", { noRepo = true })
    end)

    it("RummyAct! sends set mode=act with noRepo via bang", function()
      vim.cmd("RummyAct! fix")
      assert_run_set("act", { noRepo = true })
    end)
  end)

  -- Run + Test commands
  describe("run and test", function()
    it("RummyRun executes command and sends set mode=act via input callback", function()
      vim.cmd("RummyRun echo hello")
      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("act", msg.params.attributes.mode)
      assert.is_not_nil(msg.params.body:match("selection"))
    end)

    it("RummyTest with args sets command", function()
      vim.cmd("RummyTest make test")
      assert.are.equals(0, #sent)
      assert.is_not_nil(notifications[1].msg:match("Test command set"))
    end)

    it("RummyTest without args runs saved command", function()
      vim.cmd("RummyTest make test")
      sent = {}
      vim.cmd("RummyTest")
      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("act", msg.params.attributes.mode)
      assert.is_not_nil(msg.params.body:match("make test"))
    end)

    it("RummyTestAuto runs and auto-sends without prompt", function()
      vim.cmd("RummyTest make test")
      sent = {}
      vim.cmd("RummyTestAuto")
      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("act", msg.params.attributes.mode)
      assert.is_not_nil(msg.params.body:match("make test"))
    end)

    it("RummyTest with no saved command warns", function()
      -- Reset test command by requiring fresh module state
      require("rummy.commands")._test_command = nil
      vim.cmd("RummyTest")
      assert.is_not_nil(notifications[#notifications].msg:match("No test command"))
    end)
  end)

  -- Model picker
  describe("model picker", function()
    it("RummyModel with direct arg sets selection", function()
      vim.cmd("RummyModel sonnet")
      assert.is_not_nil(notifications[1].msg:match("sonnet"))
    end)

    it("RummyModel picker uses display field and hot-swaps on existing run", function()
      local original_get = client.get_available_models
      client.get_available_models = function()
        return {
          { alias = "sonnet", actual = "claude-sonnet-4", display = "Sonnet 4" },
          { alias = "opus", actual = "claude-opus-4", display = "Opus 4" },
        }
      end

      local picked_items = nil
      vim.ui.select = function(items, opts, on_choice)
        picked_items = items
        on_choice(items[1])
      end

      vim.cmd("RummyModel")

      assert.are.equals("Sonnet 4", picked_items[1])
      assert.are.equals("Opus 4", picked_items[2])
      -- 2.0.0: hot-swap is a body-less set on run://<alias> with model in attrs.
      local found_swap = false
      for _, s in ipairs(sent) do
        if s.method == "set" and s.params.path and s.params.path:match("^run://")
            and s.params.attributes and s.params.attributes.model then
          found_swap = true
        end
      end
      assert.is_true(found_swap, "Expected set on run:// with model attribute")

      client.get_available_models = original_get
    end)
  end)

  -- Diff push error handling (new contract: key, tool, accept/reject)
  describe("diff error findings", function()
    it("auto-rejects findings with null patch", function()
      diff.push({
        key = "/:edit/77",
        tool = "edit",
        file = "AGENTS.md",
        patch = nil,
        run = "run-err-1",
      })

      -- 2.0.0: rejection is a set state=cancelled on the proposal entry.
      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("cancelled", msg.params.state)
      assert.are.equals("/:edit/77", msg.params.path)
    end)

    it("auto-rejects findings with nil patch regardless of other fields", function()
      diff.push({
        key = "/:edit/78",
        tool = "edit",
        file = "AGENTS.md",
        patch = nil,
        run = "run-err-3",
      })

      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("cancelled", msg.params.state)
      assert.are.equals("/:edit/78", msg.params.path)
    end)

    it("does not queue null-patch findings for diff display", function()
      local count_before = diff.pending_count()
      diff.push({
        key = "/:edit/88",
        tool = "edit",
        file = "foo.lua",
        patch = nil,
        run = "run-err-2",
      })
      assert.are.equals(count_before, diff.pending_count())
    end)
  end)

  -- Diff delegation
  describe("diff commands", function()
    it("RummyAccept does not crash with no pending", function()
      assert.has_no.errors(function() vim.cmd("RummyAccept") end)
    end)

    it("RummyReject does not crash with no pending", function()
      assert.has_no.errors(function() vim.cmd("RummyReject") end)
    end)

    it("RummyNext does not crash with no pending", function()
      assert.has_no.errors(function() vim.cmd("RummyNext") end)
    end)

    it("RummyPrev does not crash with no pending", function()
      assert.has_no.errors(function() vim.cmd("RummyPrev") end)
    end)

    it("RummyStop aborts pending diffs and stops", function()
      -- Buffer-per-run: RummyStop acts on this buffer's associated run.
      vim.b.rummy_run = "test-run-123"

      assert.has_no.errors(function() vim.cmd("RummyStop") end)
      assert.is_not_nil(notifications[#notifications].msg:match("Stopped"))
    end)

    it("RummyYolo toggles yolo mode", function()
      local was = diff.is_yolo()
      vim.cmd("RummyYolo")
      assert.are_not.equals(was, diff.is_yolo())
      -- Toggle back
      vim.cmd("RummyYolo")
      assert.are.equals(was, diff.is_yolo())
    end)
  end)

  -- Run management commands
  describe("run management commands", function()
    it("RummyRename rejects invalid names", function()
      vim.cmd("RummyRename bad-name!")
      assert.is_not_nil(notifications[#notifications].msg:match("a%-zA%-Z0%-9_"))
    end)

    it("RummyRename sends mv on run:// entries for this buffer's run", function()
      vim.b.rummy_run = "old_run"

      vim.cmd("RummyRename new_name")
      -- 2.0.0: rename is an mv between run://<old> and run://<new>.
      local msg = last_sent()
      assert.are.equals("mv", msg.method)
      assert.are.equals("old_run", msg.params.run)
      assert.are.equals("run://old_run", msg.params.from)
      assert.are.equals("run://new_name", msg.params.to)
    end)

    it("RummyRuns picker sends getRuns", function()
      -- RummyRuns unconditionally shows the picker. Prove the RPC goes out.
      local called = false
      for _, s in ipairs(sent) do
        if s.method == "getRuns" then called = true end
      end
      vim.cmd("RummyRuns")
      for _, s in ipairs(sent) do
        if s.method == "getRuns" then called = true end
      end
      assert.is_true(called, "Expected getRuns to have been sent")
    end)
  end)

  -- AI metacommand routing
  describe("AI metacommand", function()
    it("AI with no args toggles modal", function()
      assert.has_no.errors(function()
        vim.cmd("AI")
        vim.cmd("AI") -- close
      end)
    end)

    it("AI with text defaults to ask", function()
      vim.cmd("AI hello there")
      assert_run_set("ask")
    end)

    it("AI ? routes to ask", function()
      vim.cmd("AI ? what is this")
      assert_run_set("ask")
    end)

    it("AI : routes to act", function()
      vim.cmd("AI : fix this")
      assert_run_set("act")
    end)

    it("AI ?? routes to ask with new run", function()
      vim.cmd("AI ?? fresh start")
      assert_has_anonymous_start()
      assert_run_set("ask")
    end)

    it("AI :: routes to act with new run", function()
      vim.cmd("AI :: fresh fix")
      assert_has_anonymous_start()
      assert_run_set("act")
    end)

    it("AI ??? routes to ask with noRepo", function()
      vim.cmd("AI ??? bare question")
      assert_run_set("ask", { noRepo = true })
    end)

    it("AI ???? routes to ask with fork", function()
      vim.cmd("AI ???? branched question")
      assert_run_set("ask", { fork = true })
    end)

    it("AI /ping routes to RummyPing", function()
      vim.cmd("AI /ping")
      assert.are.equals("ping", last_sent().method)
    end)

    it("AI /clear routes to RummyClear", function()
      assert.has_no.errors(function() vim.cmd("AI /clear") end)
      assert.is_not_nil(notifications[#notifications].msg:match("cleared"))
    end)

    it("AI /stop routes to RummyStop", function()
      assert.has_no.errors(function() vim.cmd("AI /stop") end)
      assert.is_not_nil(notifications[#notifications].msg:match("Stopped"))
    end)

    it("AI ... injects message via body-only set on this buffer's run", function()
      vim.b.rummy_run = "test_run"

      vim.cmd("AI ... fix the tests too")
      -- 2.0.0: inject is a body-only set on run://<alias>.
      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("run://test_run", msg.params.path)
      assert.are.equals("fix the tests too", msg.params.body)
    end)

    it("AI ... warns when this buffer has no run", function()
      vim.b.rummy_run = nil

      vim.cmd("AI ... some message")
      assert.is_not_nil(notifications[#notifications].msg:match("No active run"))
    end)
  end)

  -- Buffer→run association (S-2.2, S-2.5)
  describe("buffer run association", function()
    it("vim.b.rummy_run is the authoritative source for active_run", function()
      vim.b.rummy_run = "buffer_run"

      -- AI ... targets the buffer-local run via set run://<buffer_run>.
      vim.cmd("AI ... test message")
      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("run://buffer_run", msg.params.path)
      assert.are.equals("test message", msg.params.body)
    end)

    it("file/constraint is project-scoped (no run param)", function()
      vim.b.rummy_run = "buffer_run"

      vim.cmd("RummyActive")
      -- file/constraint is a project-level overlay. No run param at all.
      local msg = last_sent()
      assert.are.equals("file/constraint", msg.method)
      assert.are.equals("active", msg.params.visibility)
      assert.is_nil(msg.params.run)
    end)

    it("directory write guard prevents writing to directories", function()
      local diff_mod = require("rummy.diff")
      -- Push a finding with file = "." which resolves to a directory
      assert.has_no.errors(function()
        diff_mod.push({
          key = "set://.",
          tool = "set",
          file = ".",
          patch = "--- a/.\n+++ b/.\n@@ -1,1 +1,1 @@\n-old\n+new\n",
          run = "test_run",
        })
      end)
    end)
  end)
end)
