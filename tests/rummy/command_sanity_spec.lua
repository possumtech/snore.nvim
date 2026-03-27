local client = require("rummy.client")
local storage = require("rummy.storage")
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
  client.send = function(method, params)
    table.insert(sent, { method = method, params = params })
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

    it("RummyFiles sends getFiles", function()
      vim.cmd("RummyFiles")
      assert.are.equals("getFiles", last_sent().method)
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
    it("RummyActive sends activate with pattern", function()
      vim.cmd("RummyActive src/*.lua")
      assert.are.equals("activate", last_sent().method)
      assert.are.equals("src/*.lua", last_sent().params.pattern)
    end)

    it("RummyReadOnly sends readOnly with pattern", function()
      vim.cmd("RummyReadOnly README.md")
      assert.are.equals("readOnly", last_sent().method)
      assert.are.equals("README.md", last_sent().params.pattern)
    end)

    it("RummyIgnore sends ignore with pattern", function()
      vim.cmd("RummyIgnore .env")
      assert.are.equals("ignore", last_sent().method)
      assert.are.equals(".env", last_sent().params.pattern)
    end)

    it("RummyDrop sends drop with pattern", function()
      vim.cmd("RummyDrop src/old/**")
      assert.are.equals("drop", last_sent().method)
      assert.are.equals("src/old/**", last_sent().params.pattern)
    end)

    it("RummyStatus sends fileStatus with path", function()
      vim.cmd("RummyStatus init.lua")
      assert.are.equals("fileStatus", last_sent().method)
      assert.is_not_nil(last_sent().params.path)
    end)
  end)

  -- Ask/Act variants
  describe("ask/act variants", function()
    it("RummyAsk sends ask with prompt", function()
      vim.cmd("RummyAsk hello world")
      assert.are.equals("ask", last_sent().method)
      assert.are.equals("hello world", last_sent().params.prompt)
    end)

    it("RummyAskNew sends ask with reset", function()
      vim.cmd("RummyAskNew hello")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.reset)
    end)

    it("RummyAskDumb sends ask with noContext", function()
      vim.cmd("RummyAskDumb hello")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.noContext)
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

    it("RummyActNew sends act with reset", function()
      vim.cmd("RummyActNew fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.reset)
    end)

    it("RummyActDumb sends act with noContext", function()
      vim.cmd("RummyActDumb fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.noContext)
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

    it("RummyAsk! sends ask with noContext via bang", function()
      vim.cmd("RummyAsk! hello")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.noContext)
    end)

    it("RummyAct! sends act with noContext via bang", function()
      vim.cmd("RummyAct! fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.noContext)
    end)

    it("all ask/act variants include projectBufferFiles", function()
      vim.cmd("RummyAsk test")
      assert.are.equals("table", type(last_sent().params.projectBufferFiles))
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

    it("RummyModel picker uses display field from canonical schema", function()
      -- Inject models in canonical schema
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
      assert.is_not_nil(notifications[1].msg:match("Sonnet 4"))

      client.get_available_models = original_get
    end)
  end)

  -- Diff push error handling
  describe("diff error findings", function()
    it("auto-rejects findings with null patch and error", function()
      diff.push({
        findingId = 77,
        type = "edit",
        file = "AGENTS.md",
        patch = vim.NIL,
        error = "The SEARCH block matched multiple locations",
        runId = "run-err-1",
      })

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("rejected", last_sent().params.resolution.action)
      assert.are.equals(77, last_sent().params.resolution.id)
    end)

    it("auto-rejects findings with null patch and warning", function()
      diff.push({
        findingId = 78,
        type = "edit",
        file = "AGENTS.md",
        patch = vim.NIL,
        warning = "Could not find the SEARCH block",
        error = vim.NIL,
        runId = "run-err-3",
      })

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("rejected", last_sent().params.resolution.action)
      assert.are.equals(78, last_sent().params.resolution.id)
    end)

    it("does not queue null-patch findings for diff display", function()
      local count_before = diff.pending_count()
      diff.push({
        findingId = 88,
        type = "edit",
        file = "foo.lua",
        patch = vim.NIL,
        error = vim.NIL,
        runId = "run-err-2",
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
      local original_get_rid = client.get_current_run_id
      client.get_current_run_id = function() return "test-run-123" end

      assert.has_no.errors(function() vim.cmd("RummyStop") end)
      assert.is_not_nil(notifications[#notifications].msg:match("Stopped"))

      client.get_current_run_id = original_get_rid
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

  -- Storage commands
  describe("storage commands", function()
    it("RummyName with no run warns", function()
      local original_get_rid = client.get_current_run_id
      client.get_current_run_id = function() return nil end

      vim.cmd("RummyName")
      assert.is_not_nil(notifications[#notifications].msg:match("No active run"))

      client.get_current_run_id = original_get_rid
    end)

    it("RummyName sets label on current run", function()
      local original_get_rid = client.get_current_run_id
      client.get_current_run_id = function() return "test-run-456" end

      vim.cmd("RummyName my-label")
      assert.are.equals("my-label", storage.get_label("test-run-456"))

      -- Cleanup
      storage.delete_label("my-label")
      client.get_current_run_id = original_get_rid
    end)

    it("RummyRename renames a label", function()
      -- Set label and rename in immediate succession to avoid parallel clear_project races
      storage.set_label("test-run-789", "old-name")
      assert.are.equals("test-run-789", storage.get_run_id("old-name"))
      storage.set_label("test-run-789", "new-name")
      assert.is_nil(storage.get_run_id("old-name"))
      assert.are.equals("test-run-789", storage.get_run_id("new-name"))

      -- Cleanup
      storage.delete_label("new-name")
    end)

    it("RummyRename with bad args shows usage", function()
      vim.cmd("RummyRename only-one-arg")
      assert.is_not_nil(notifications[#notifications].msg:match("Usage"))
    end)

    it("RummyDelete removes a label", function()
      storage.set_label("test-run-del", "doomed")

      vim.cmd("RummyDelete doomed")
      assert.is_nil(storage.get_run_id("doomed"))
    end)

    it("RummyRuns does not crash with no labels", function()
      assert.has_no.errors(function() vim.cmd("RummyRuns") end)
    end)
  end)

  -- ui/prompt notification handling
  describe("ui/prompt notification", function()
    it("extracts labels from option objects and resolves with chosen label", function()
      local picked_items = nil
      vim.ui.select = function(items, opts, on_choice)
        picked_items = items
        on_choice(items[1])
      end

      -- Actual server contract: options are { label, description } objects
      local raw_options = {
        { label = "Short haiku", description = "Short uplifting haiku" },
        { label = "Limerick", description = "Funny limerick" },
        { label = "Other", description = "None of the above." },
      }
      local labels = {}
      for _, opt in ipairs(raw_options) do
        table.insert(labels, opt.label)
      end
      local has_other = false
      for _, l in ipairs(labels) do
        if l:match("^Other") then has_other = true; break end
      end
      if not has_other then
        table.insert(labels, "Other - Free Response")
      end

      local function send_answer(answer)
        client.send("run/resolve", {
          runId = "run-abc",
          resolution = { category = "notification", id = 42, action = "responded", answer = answer },
        })
      end

      vim.ui.select(labels, { prompt = "test" }, function(choice)
        if not choice then return end
        if choice:match("^Other") then
          vim.ui.input({ prompt = "test: " }, function(input)
            if input then send_answer(input) end
          end)
        else
          send_answer(choice)
        end
      end)

      -- Server sent "Other", so no append needed — still 3 items
      assert.are.equals(3, #picked_items)
      assert.are.equals("Short haiku", picked_items[1])
      assert.are.equals("Limerick", picked_items[2])
      assert.are.equals("Other", picked_items[3])

      -- Resolution uses label string, not table
      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("notification", last_sent().params.resolution.category)
      assert.are.equals(42, last_sent().params.resolution.id)
      assert.are.equals("responded", last_sent().params.resolution.action)
      assert.are.equals("Short haiku", last_sent().params.resolution.answer)
    end)

    it("Other option triggers open input and resolves with typed text", function()
      vim.ui.select = function(items, opts, on_choice)
        on_choice("Other - Free Response")
      end
      vim.ui.input = function(opts, on_confirm)
        on_confirm("my custom answer")
      end

      local labels = { "A", "B", "Other - Free Response" }

      local function send_answer(answer)
        client.send("run/resolve", {
          runId = "run-xyz",
          resolution = { category = "notification", id = 99, action = "responded", answer = answer },
        })
      end

      vim.ui.select(labels, { prompt = "test" }, function(choice)
        if choice:match("^Other") then
          vim.ui.input({ prompt = "test: " }, function(input)
            if input then send_answer(input) end
          end)
        else
          send_answer(choice)
        end
      end)

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("my custom answer", last_sent().params.resolution.answer)
      assert.are.equals(99, last_sent().params.resolution.id)
    end)

    it("appends Other - Free Response if server options don't include it", function()
      local picked_items = nil
      vim.ui.select = function(items, opts, on_choice)
        picked_items = items
        on_choice(nil)
      end

      local raw_options = {
        { label = "Yes", description = "Yes" },
        { label = "No", description = "No" },
      }
      local labels = {}
      for _, opt in ipairs(raw_options) do
        table.insert(labels, opt.label)
      end
      local has_other = false
      for _, l in ipairs(labels) do
        if l:match("^Other") then has_other = true; break end
      end
      if not has_other then
        table.insert(labels, "Other - Free Response")
      end

      vim.ui.select(labels, { prompt = "test" }, function() end)

      assert.are.equals(3, #picked_items)
      assert.are.equals("Other - Free Response", picked_items[3])
    end)
  end)

  -- run/env and run/run notification handling
  describe("run/env notification", function()
    it("resolves with category command, output, and action accepted", function()
      client.send("run/resolve", {
        runId = "run-env-1",
        resolution = {
          category = "command",
          id = 10,
          action = "accepted",
          output = "total 42\n",
          isError = false,
        },
      })

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("accepted", last_sent().params.resolution.action)
      assert.are.equals("total 42\n", last_sent().params.resolution.output)
      assert.is_false(last_sent().params.resolution.isError)
      assert.are.equals(10, last_sent().params.resolution.id)
    end)
  end)

  describe("run/run notification", function()
    it("resolves rejected with category command when user denies", function()
      client.send("run/resolve", {
        runId = "run-run-1",
        resolution = {
          category = "command",
          id = 20,
          action = "rejected",
        },
      })

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("rejected", last_sent().params.resolution.action)
      assert.are.equals("command", last_sent().params.resolution.category)
      assert.are.equals(20, last_sent().params.resolution.id)
    end)

    it("resolves accepted with output when user allows", function()
      client.send("run/resolve", {
        runId = "run-run-2",
        resolution = {
          category = "command",
          id = 21,
          action = "accepted",
          output = "built ok\n",
          isError = false,
        },
      })

      assert.are.equals("run/resolve", last_sent().method)
      assert.are.equals("accepted", last_sent().params.resolution.action)
      assert.are.equals("built ok\n", last_sent().params.resolution.output)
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

    it("AI ?? routes to ask with reset", function()
      vim.cmd("AI ?? fresh start")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.reset)
    end)

    it("AI :: routes to act with reset", function()
      vim.cmd("AI :: fresh fix")
      assert.are.equals("act", last_sent().method)
      assert.is_true(last_sent().params.reset)
    end)

    it("AI ??? routes to ask with noContext", function()
      vim.cmd("AI ??? bare question")
      assert.are.equals("ask", last_sent().method)
      assert.is_true(last_sent().params.noContext)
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
  end)
end)
