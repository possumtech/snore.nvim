local rummy = require("rummy")
local client = require("rummy.client")
local diff = require("rummy.diff")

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

  save("notify_fn", vim.notify)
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

  save("echo", vim.api.nvim_echo)
  vim.api.nvim_echo = function() end

  save("redrawstatus", vim.cmd.redrawstatus)
  vim.cmd.redrawstatus = function() end
end

local function restore_mocks()
  client.send = originals.send
  client.init_project = originals.init_project
  vim.notify = originals.notify_fn
  vim.ui.select = originals.ui_select
  vim.ui.input = originals.ui_input
  vim.fn.system = originals.system
  vim.api.nvim_echo = originals.echo
  if originals.redrawstatus then vim.cmd.redrawstatus = originals.redrawstatus end
  originals = {}
end

local function last_sent()
  return sent[#sent]
end

local function dispatch(payload)
  client._test_handle_notification(payload)
end

describe("notification dispatch chain", function()
  before_each(function()
    rummy.setup({ port = 3045 })
    install_mocks()
    client.reset_run_stats()
  end)

  after_each(function()
    restore_mocks()
  end)

  -- ── run/step/completed ──────────────────────────────────────────────

  describe("run/step/completed", function()
    local function make_completed(turn_overrides, param_overrides)
      local turn = {
        sequence = 1,
        system = "You are an assistant.",
        user = "Hello",
        errors = {},
        warnings = {},
        infos = {},
        assistant = {
          content = vim.NIL,
          reasoning_content = vim.NIL,
          todo = {},
          next_todo = vim.NIL,
          known = vim.NIL,
          unknown = vim.NIL,
          summary = vim.NIL,
        },
        usage = { prompt_tokens = 100, completion_tokens = 50, total_tokens = 150 },
        model = { alias = "xpro", actual = "x-ai/grok-4", display = "xpro" },
      }
      if turn_overrides then
        for k, v in pairs(turn_overrides) do
          if k == "assistant" then
            for ak, av in pairs(v) do turn.assistant[ak] = av end
          else
            turn[k] = v
          end
        end
      end
      local params = {
        method = "run/step/completed",
        params = vim.tbl_extend("force", { runId = "run-dispatch-1", turn = turn }, param_overrides or {}),
      }
      return params
    end

    it("all-null optional fields do not crash", function()
      assert.has_no.errors(function()
        dispatch(make_completed())
      end)
    end)

    it("summary sets run_status_text", function()
      dispatch(make_completed({ assistant = { summary = "Done reading files." } }))
      assert.are.equals("Done reading files.", client.get_run_status_text())
    end)

    it("next_todo falls back to tool:argument when description is nil", function()
      dispatch(make_completed({
        assistant = { next_todo = { description = vim.NIL, tool = "read", argument = "file.lua" } },
      }))
      assert.are.equals("read: file.lua", client.get_run_status_text())
    end)

    it("model info updates model_display", function()
      dispatch(make_completed({}, { model = { alias = "sonnet-5", actual = "claude-sonnet-5" } }))
      local display = client.get_model_display()
      assert.is_not_nil(display:match("sonnet%-5"))
    end)

    it("warnings array renders without crash", function()
      assert.has_no.errors(function()
        dispatch(make_completed({
          warnings = {{ content = "Low context budget", protocol = "warning" }},
        }))
      end)
    end)

    it("usage tokens accumulate", function()
      dispatch(make_completed({ usage = { prompt_tokens = 200, completion_tokens = 100, total_tokens = 300 } }))
      dispatch(make_completed({ usage = { prompt_tokens = 50, completion_tokens = 25, total_tokens = 75 } }))
      local tok_in, tok_out = client.get_run_tokens()
      assert.are.equals(250, tok_in)
      assert.are.equals(125, tok_out)
    end)

    it("status is set to completed", function()
      dispatch(make_completed())
      assert.are.equals("completed", client.get_run_status())
    end)

    it("turn sequence is tracked", function()
      dispatch(make_completed({ sequence = 7 }))
      assert.are.equals(7, client.get_run_turn())
    end)

    it("cost accumulates when provided", function()
      dispatch(make_completed({ usage = { prompt_tokens = 0, completion_tokens = 0, cost = 0.0012 } }))
      dispatch(make_completed({ usage = { prompt_tokens = 0, completion_tokens = 0, cost = 0.0008 } }))
      local cost = client.get_run_cost()
      assert.is_near(0.0020, cost, 0.00001)
    end)

    it("nil turn in params does not crash", function()
      assert.has_no.errors(function()
        dispatch({ method = "run/step/completed", params = { runId = "run-nil-turn" } })
      end)
    end)
  end)

  -- ── run/progress ────────────────────────────────────────────────────

  describe("run/progress", function()
    it("thinking status updates run_status", function()
      dispatch({ method = "run/progress", params = { status = "thinking", turn = 1 } })
      assert.are.equals("thinking", client.get_run_status())
    end)

    it("processing status updates run_status", function()
      dispatch({ method = "run/progress", params = { status = "processing", turn = 2 } })
      assert.are.equals("processing", client.get_run_status())
    end)

    it("null model fields do not crash and display unchanged", function()
      local before = client.get_model_display()
      assert.has_no.errors(function()
        dispatch({ method = "run/progress", params = { status = "thinking", model = vim.NIL } })
      end)
      assert.are.equals(before, client.get_model_display())
    end)

    it("turn sequence tracked from progress", function()
      dispatch({ method = "run/progress", params = { status = "thinking", turn = 5 } })
      assert.are.equals(5, client.get_run_turn())
    end)

    it("model info updates display from progress", function()
      dispatch({ method = "run/progress", params = { status = "thinking", model = { alias = "opus-5" } } })
      assert.is_not_nil(client.get_model_display():match("opus%-5"))
    end)
  end)

  -- ── ui/prompt ───────────────────────────────────────────────────────

  describe("ui/prompt", function()
    it("normal options trigger vim.ui.select with labels + Other", function()
      local picked_items = nil
      vim.ui.select = function(items, opts, on_choice)
        picked_items = items
        on_choice(nil)
      end

      dispatch({
        method = "ui/prompt",
        params = {
          runId = "run-prompt-1",
          findingId = 42,
          question = "Pick a style",
          options = {
            { label = "Haiku", description = "Short poem" },
            { label = "Limerick", description = "Funny verse" },
          },
        },
      })

      assert.are.equals(3, #picked_items)
      assert.are.equals("Haiku", picked_items[1])
      assert.are.equals("Limerick", picked_items[2])
      assert.are.equals("Other - Free Response", picked_items[3])
    end)

    it("server Other is stripped and our Other appended", function()
      local picked_items = nil
      vim.ui.select = function(items, opts, on_choice)
        picked_items = items
        on_choice(nil)
      end

      dispatch({
        method = "ui/prompt",
        params = {
          runId = "run-prompt-2",
          findingId = 43,
          question = "Choose",
          options = {
            { label = "Yes", description = "Agree" },
            { label = "Other", description = "None of the above" },
          },
        },
      })

      assert.are.equals(2, #picked_items)
      assert.are.equals("Yes", picked_items[1])
      assert.are.equals("Other - Free Response", picked_items[2])
    end)

    it("user selects real option sends resolve with responded", function()
      vim.ui.select = function(items, opts, on_choice)
        on_choice("Haiku")
      end

      dispatch({
        method = "ui/prompt",
        params = {
          runId = "run-prompt-3",
          findingId = 44,
          question = "Pick",
          options = { { label = "Haiku", description = "Poem" } },
        },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("notification", msg.params.resolution.category)
      assert.are.equals("responded", msg.params.resolution.action)
      assert.are.equals("Haiku", msg.params.resolution.answer)
      assert.are.equals(44, msg.params.resolution.id)
    end)

    it("user selects Other triggers vim.ui.input and sends typed answer", function()
      vim.ui.select = function(items, opts, on_choice)
        on_choice("Other - Free Response")
      end
      vim.ui.input = function(opts, on_confirm)
        on_confirm("custom answer")
      end

      dispatch({
        method = "ui/prompt",
        params = {
          runId = "run-prompt-4",
          findingId = 45,
          question = "Pick",
          options = { { label = "A", description = "A" } },
        },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("custom answer", msg.params.resolution.answer)
    end)

    it("user cancels select (nil) does not crash and no resolve sent", function()
      vim.ui.select = function(items, opts, on_choice)
        on_choice(nil)
      end
      sent = {}

      assert.has_no.errors(function()
        dispatch({
          method = "ui/prompt",
          params = {
            runId = "run-prompt-5",
            findingId = 46,
            question = "Pick",
            options = { { label = "X", description = "X" } },
          },
        })
      end)

      assert.are.equals(0, #sent)
    end)

    it("user cancels input after Other does not send resolve", function()
      vim.ui.select = function(items, opts, on_choice)
        on_choice("Other - Free Response")
      end
      vim.ui.input = function(opts, on_confirm)
        on_confirm(nil)
      end
      sent = {}

      dispatch({
        method = "ui/prompt",
        params = {
          runId = "run-prompt-6",
          findingId = 47,
          question = "Pick",
          options = { { label = "A", description = "A" } },
        },
      })

      assert.are.equals(0, #sent)
    end)
  end)

  -- ── editor/diff ─────────────────────────────────────────────────────

  describe("editor/diff", function()
    it("null patch is auto-rejected via diff.push", function()
      dispatch({
        method = "editor/diff",
        params = {
          findingId = 100,
          type = "edit",
          file = "test.lua",
          patch = vim.NIL,
          runId = "run-diff-1",
        },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("rejected", msg.params.resolution.action)
      assert.are.equals(100, msg.params.resolution.id)
    end)

    it("null patch with warning text is rejected with warning as reason", function()
      dispatch({
        method = "editor/diff",
        params = {
          findingId = 101,
          type = "edit",
          file = "test.lua",
          patch = vim.NIL,
          warning = "Could not find SEARCH block",
          runId = "run-diff-2",
        },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("rejected", msg.params.resolution.action)
    end)

    it("null patch does not increase pending count", function()
      local before = diff.pending_count()
      dispatch({
        method = "editor/diff",
        params = {
          findingId = 102,
          type = "edit",
          file = "test.lua",
          patch = vim.NIL,
          runId = "run-diff-3",
        },
      })
      assert.are.equals(before, diff.pending_count())
    end)
  end)

  -- ── run/env + run/run ───────────────────────────────────────────────

  describe("run/env and run/run", function()
    it("with yolo OFF triggers vim.ui.input", function()
      local input_called = false
      vim.ui.input = function(opts, on_confirm)
        input_called = true
        on_confirm("y")
      end

      diff.set_yolo(false)
      dispatch({
        method = "run/env",
        params = { command = "echo hello", findingId = 200, runId = "run-env-1" },
      })

      assert.is_true(input_called)
    end)

    it("user allows executes system and resolves accepted with output", function()
      vim.fn.system = function(cmd)
        return "output text\n"
      end
      vim.ui.input = function(opts, on_confirm)
        on_confirm("")
      end

      diff.set_yolo(false)
      dispatch({
        method = "run/env",
        params = { command = "ls", findingId = 201, runId = "run-env-2" },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("accepted", msg.params.resolution.action)
      assert.are.equals("output text\n", msg.params.resolution.output)
      assert.are.equals("command", msg.params.resolution.category)
    end)

    it("user denies resolves rejected", function()
      vim.ui.input = function(opts, on_confirm)
        on_confirm(nil)
      end

      diff.set_yolo(false)
      dispatch({
        method = "run/run",
        params = { command = "rm -rf /", findingId = 202, runId = "run-run-1" },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("rejected", msg.params.resolution.action)
      assert.are.equals("command", msg.params.resolution.category)
    end)

    it("with yolo ON executes immediately without input", function()
      local input_called = false
      vim.ui.input = function(opts, on_confirm)
        input_called = true
        on_confirm("")
      end
      vim.fn.system = function() return "auto\n" end

      diff.set_yolo(true)
      dispatch({
        method = "run/env",
        params = { command = "echo yolo", findingId = 203, runId = "run-env-3" },
      })
      diff.set_yolo(false)

      assert.is_false(input_called)
      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("accepted", msg.params.resolution.action)
    end)

    it("run/run method dispatches to command handler", function()
      vim.ui.input = function(opts, on_confirm)
        on_confirm("")
      end
      vim.fn.system = function() return "built ok\n" end

      diff.set_yolo(false)
      dispatch({
        method = "run/run",
        params = { command = "make build", findingId = 204, runId = "run-run-2" },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.are.equals("accepted", msg.params.resolution.action)
      assert.are.equals("built ok\n", msg.params.resolution.output)
    end)

    it("resolve includes isError field", function()
      vim.ui.input = function(opts, on_confirm)
        on_confirm("")
      end
      vim.fn.system = function() return "output\n" end

      diff.set_yolo(false)
      dispatch({
        method = "run/env",
        params = { command = "echo hi", findingId = 205, runId = "run-env-4" },
      })

      local msg = last_sent()
      assert.are.equals("run/resolve", msg.method)
      assert.is_not_nil(msg.params.resolution.isError)
    end)
  end)

  -- ── Error resilience ────────────────────────────────────────────────

  describe("error resilience", function()
    it("missing assistant key on turn does not crash", function()
      assert.has_no.errors(function()
        dispatch({
          method = "run/step/completed",
          params = {
            runId = "run-resilience-1",
            turn = {
              sequence = 1,
              user = "hello",
              usage = {},
            },
          },
        })
      end)
    end)

    it("empty params does not crash", function()
      assert.has_no.errors(function()
        dispatch({ method = "run/step/completed", params = {} })
      end)
      assert.has_no.errors(function()
        dispatch({ method = "run/progress", params = {} })
      end)
    end)

    it("unknown method is silently ignored", function()
      assert.has_no.errors(function()
        dispatch({ method = "totally/unknown", params = { foo = "bar" } })
      end)
      assert.are.equals(0, #sent)
    end)

    it("nil method does not crash", function()
      assert.has_no.errors(function()
        dispatch({ params = { foo = "bar" } })
      end)
    end)

    it("ui/prompt with empty options does not crash", function()
      local select_called = false
      vim.ui.select = function(items, opts, on_choice)
        select_called = true
        on_choice(nil)
      end

      assert.has_no.errors(function()
        dispatch({
          method = "ui/prompt",
          params = { runId = "run-r-2", findingId = 1, question = "?", options = {} },
        })
      end)
      assert.is_true(select_called)
    end)

    it("run/step/completed with vim.NIL model does not crash", function()
      assert.has_no.errors(function()
        dispatch({
          method = "run/step/completed",
          params = {
            runId = "run-r-3",
            model = vim.NIL,
            turn = {
              sequence = 1,
              assistant = { summary = "ok" },
              usage = {},
              model = vim.NIL,
            },
          },
        })
      end)
    end)

    it("run/progress with no status defaults to thinking", function()
      dispatch({ method = "run/progress", params = {} })
      assert.are.equals("thinking", client.get_run_status())
    end)
  end)
end)
