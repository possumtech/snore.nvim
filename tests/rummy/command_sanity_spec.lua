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
      if method == "startRun" then
        mock_result = { run = (params.model or "test") .. "_mock_run" }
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
    vim.b.rummy_run = nil
    -- Set a current run so standard ask/act don't trigger model picker
    client.set_current_run("test_run")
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

    it("RummyClear resets session without RPC", function()
      assert.has_no.errors(function() vim.cmd("RummyClear") end)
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

  -- Pattern-based context commands
  describe("pattern-based", function()
    it("RummyActive sends get with run and persist", function()
      vim.cmd("RummyActive src/*.lua")
      assert.are.equals("get", last_sent().method)
      assert.are.equals("src/*.lua", last_sent().params.path)
      assert.are.equals("test_run", last_sent().params.run)
      assert.is_true(last_sent().params.persist)
    end)

    it("RummyReadOnly sends get with run, persist, and readonly", function()
      vim.cmd("RummyReadOnly README.md")
      assert.are.equals("get", last_sent().method)
      assert.are.equals("README.md", last_sent().params.path)
      assert.are.equals("test_run", last_sent().params.run)
      assert.is_true(last_sent().params.persist)
      assert.is_true(last_sent().params.readonly)
    end)

    it("RummyIgnore sends store with run, persist, and ignore", function()
      vim.cmd("RummyIgnore .env")
      assert.are.equals("store", last_sent().method)
      assert.are.equals(".env", last_sent().params.path)
      assert.are.equals("test_run", last_sent().params.run)
      assert.is_true(last_sent().params.persist)
      assert.is_true(last_sent().params.ignore)
    end)

    it("RummyDrop sends store with persist and clear", function()
      vim.cmd("RummyDrop src/old/**")
      assert.are.equals("store", last_sent().method)
      assert.are.equals("src/old/**", last_sent().params.path)
      assert.is_true(last_sent().params.persist)
      assert.is_true(last_sent().params.clear)
    end)

    it("RummyStatus sends getEntries with pattern", function()
      vim.cmd("RummyStatus init.lua")
      assert.are.equals("getEntries", last_sent().method)
      assert.is_not_nil(last_sent().params.pattern)
    end)
  end)

  -- Ask/Act variants
  describe("ask/act variants", function()
    it("RummyAsk sends ask with prompt", function()
      vim.cmd("RummyAsk hello world")
      assert.are.equals("ask", last_sent().method)
      assert.are.equals("hello world", last_sent().params.prompt)
    end)

    it("RummyAskNew creates new run then sends ask", function()
      vim.cmd("RummyAskNew hello")
      -- startRun is sent first, then ask
      local found_start = false
      for _, s in ipairs(sent) do
        if s.method == "startRun" then found_start = true end
      end
      assert.is_true(found_start, "Expected startRun call")
      assert.are.equals("ask", last_sent().method)
    end)

    it("RummyAskDumb sends ask with noRepo", function()
      vim.cmd("RummyAskDumb hello")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.noRepo)
    end)

    it("RummyAskFork sends ask with fork", function()
      vim.cmd("RummyAskFork hello")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.fork)
    end)

    it("RummyAct sends act with prompt", function()
      vim.cmd("RummyAct fix the bug")
      assert.are.equals("act", last_sent().method)
      assert.are.equals("fix the bug", last_sent().params.prompt)
    end)

    it("RummyActNew creates new run then sends act", function()
      vim.cmd("RummyActNew fix")
      local found_start = false
      for _, s in ipairs(sent) do
        if s.method == "startRun" then found_start = true end
      end
      assert.is_true(found_start, "Expected startRun call")
      assert.are.equals("act", last_sent().method)
    end)

    it("RummyActDumb sends act with noRepo", function()
      vim.cmd("RummyActDumb fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.noRepo)
    end)

    it("RummyActFork sends act with fork", function()
      vim.cmd("RummyActFork fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.fork)
    end)

    it("RummyFork sends act with fork", function()
      vim.cmd("RummyFork fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.fork)
    end)

    it("RummyAsk! sends ask with noRepo via bang", function()
      vim.cmd("RummyAsk! hello")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.noRepo)
    end)

    it("RummyAct! sends act with noRepo via bang", function()
      vim.cmd("RummyAct! fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.noRepo)
    end)
  end)

  -- Run + Test commands
  describe("run and test", function()
    it("RummyRun executes command and sends act via input callback", function()
      vim.cmd("RummyRun echo hello")
      assert.are.equals("act", last_sent().method)
      assert.is_not_nil(last_sent().params.prompt:match("selection"))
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
      assert.are.equals("act", last_sent().method)
      assert.is_not_nil(last_sent().params.prompt:match("make test"))
    end)

    it("RummyTestAuto runs and auto-sends without prompt", function()
      vim.cmd("RummyTest make test")
      sent = {}
      vim.cmd("RummyTestAuto")
      assert.are.equals("act", last_sent().method)
      assert.is_not_nil(last_sent().params.prompt:match("make test"))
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
      -- Has current run, so should hot-swap via run/config
      local found_config = false
      for _, s in ipairs(sent) do
        if s.method == "run/config" and s.params.model then found_config = true end
      end
      assert.is_true(found_config, "Expected run/config call with model")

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

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("reject", last_sent().params.resolution.action)
      assert.are.equals("/:edit/77", last_sent().params.resolution.path)
    end)

    it("auto-rejects findings with nil patch regardless of other fields", function()
      diff.push({
        key = "/:edit/78",
        tool = "edit",
        file = "AGENTS.md",
        patch = nil,
        run = "run-err-3",
      })

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("reject", last_sent().params.resolution.action)
      assert.are.equals("/:edit/78", last_sent().params.resolution.path)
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
      local original_get_run = client.get_current_run
      client.get_current_run = function() return "test-run-123" end

      assert.has_no.errors(function() vim.cmd("RummyStop") end)
      assert.is_not_nil(notifications[#notifications].msg:match("Stopped"))

      client.get_current_run = original_get_run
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

    it("RummyRename sends run/rename RPC", function()
      local original = client.get_current_run
      client.get_current_run = function() return "old_run" end

      vim.cmd("RummyRename new_name")
      assert.are.equals("run/rename", last_sent().method)
      assert.are.equals("old_run", last_sent().params.run)
      assert.are.equals("new_name", last_sent().params.name)

      client.get_current_run = original
    end)

    it("RummyRuns resolves to current run when one exists", function()
      -- With current_run set, resolve_run_then short-circuits
      vim.cmd("RummyRuns")
      -- No getRuns sent — existing run used directly
      assert.is_not_nil(require("rummy.client").get_current_run())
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
      assert.are.equals("ask", last_sent().method)
    end)

    it("AI ? routes to ask", function()
      vim.cmd("AI ? what is this")
      assert.are.equals("ask", last_sent().method)
    end)

    it("AI : routes to act", function()
      vim.cmd("AI : fix this")
      assert.are.equals("act", last_sent().method)
    end)

    it("AI ?? routes to ask with new run", function()
      vim.cmd("AI ?? fresh start")
      local found_start = false
      for _, s in ipairs(sent) do
        if s.method == "startRun" then found_start = true end
      end
      assert.is_true(found_start, "Expected startRun call")
      assert.are.equals("ask", last_sent().method)
    end)

    it("AI :: routes to act with new run", function()
      vim.cmd("AI :: fresh fix")
      local found_start = false
      for _, s in ipairs(sent) do
        if s.method == "startRun" then found_start = true end
      end
      assert.is_true(found_start, "Expected startRun call")
      assert.are.equals("act", last_sent().method)
    end)

    it("AI ??? routes to ask with noRepo", function()
      vim.cmd("AI ??? bare question")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.noRepo)
    end)

    it("AI ???? routes to ask with fork", function()
      vim.cmd("AI ???? branched question")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.fork)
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

    it("AI ... sends run/inject when run is active", function()
      local original = client.get_current_run
      client.get_current_run = function() return "test_run" end

      vim.cmd("AI ... fix the tests too")
      assert.are.equals("run/inject", last_sent().method)
      assert.are.equals("test_run", last_sent().params.run)
      assert.are.equals("fix the tests too", last_sent().params.message)

      client.get_current_run = original
    end)

    it("AI ... warns when no active run", function()
      local original = client.get_current_run
      client.get_current_run = function() return nil end

      vim.cmd("AI ... some message")
      assert.is_not_nil(notifications[#notifications].msg:match("No active run"))

      client.get_current_run = original
    end)
  end)

  -- Buffer→run association (S-2.2, S-2.5)
  describe("buffer run association", function()
    it("vim.b.rummy_run is used by active_run", function()
      local original = client.get_current_run
      client.get_current_run = function() return "global_run" end
      vim.b.rummy_run = "buffer_run"

      -- BTW inject uses active_run() — should prefer vim.b.rummy_run
      vim.cmd("AI ... test message")
      local msg = last_sent()
      assert.are.equals("run/inject", msg.method)
      assert.are.equals("buffer_run", msg.params.run)

      vim.b.rummy_run = nil
      client.get_current_run = original
    end)

    it("commands target buffer run over global run", function()
      local original = client.get_current_run
      client.get_current_run = function() return "global_run" end
      vim.b.rummy_run = "buffer_run"

      vim.cmd("RummyActive")
      local msg = last_sent()
      assert.are.equals("get", msg.method)
      assert.are.equals("buffer_run", msg.params.run)

      vim.b.rummy_run = nil
      client.get_current_run = original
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
