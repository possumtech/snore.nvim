local rummy = require("rummy")
local client = require("rummy.client")
local state = require("rummy.state")
local diff = require("rummy.diff")

local RUN = "run-dispatch-1"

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

local function make_state(overrides)
  local s = {
    run = RUN,
    turn = 1,
    status = "running",
    summary = nil,
    history = {},
    unknowns = {},
    proposed = {},
    telemetry = {
      modelAlias = "xpro",
      model = "test-model",
      temperature = 0.7,
      context_size = 32768,
      prompt_tokens = 100,
      completion_tokens = 50,
      total_tokens = 150,
      cost = 0.001,
    },
  }
  if overrides then
    for k, v in pairs(overrides) do s[k] = v end
  end
  return s
end

describe("notification dispatch chain", function()
  before_each(function()
    rummy.setup({ port = 3045 })
    install_mocks()
  end)

  after_each(function()
    restore_mocks()
  end)

  -- ── run/state ──────────────────────────────────────────────────────

  describe("run/state", function()
    it("all-null optional fields do not crash", function()
      assert.has_no.errors(function()
        dispatch({
          method = "run/state",
          params = make_state({
            summary = vim.NIL,
            history = vim.NIL,
            unknowns = vim.NIL,
            proposed = vim.NIL,
            telemetry = vim.NIL,
          }),
        })
      end)
    end)

    it("summary sets run_status_text", function()
      dispatch({
        method = "run/state",
        params = make_state({ summary = "Done reading files." }),
      })
      assert.are.equals("Done reading files.", state.get_run_status_text(RUN))
    end)

    it("telemetry model alias becomes the display", function()
      dispatch({
        method = "run/state",
        params = make_state(),
      })
      local display = state.get_model_display(RUN)
      assert.are.equals("xpro", display)
    end)

    it("telemetry tokens are set directly", function()
      dispatch({
        method = "run/state",
        params = make_state({
          telemetry = {
            modelAlias = "xpro",
            prompt_tokens = 500,
            completion_tokens = 200,
            cost = 0.005,
          },
        }),
      })
      local tok_in, tok_out = state.get_run_tokens(RUN)
      assert.are.equals(500, tok_in)
      assert.are.equals(200, tok_out)
    end)

    it("status is set from state", function()
      dispatch({
        method = "run/state",
        params = make_state({ status = "completed" }),
      })
      assert.are.equals("completed", state.get_run_status(RUN))
    end)

    it("turn sequence is tracked", function()
      dispatch({
        method = "run/state",
        params = make_state({ turn = 7 }),
      })
      assert.are.equals(7, state.get_run_turn(RUN))
    end)

    it("cost from telemetry sets cost directly", function()
      dispatch({
        method = "run/state",
        params = make_state({
          telemetry = {
            modelAlias = "xpro",
            prompt_tokens = 0,
            completion_tokens = 0,
            cost = 0.0042,
          },
        }),
      })
      local cost = state.get_run_cost(RUN)
      assert.is_near(0.0042, cost, 0.00001)
    end)

    it("nil params does not crash", function()
      assert.has_no.errors(function()
        dispatch({ method = "run/state", params = {} })
      end)
    end)

    it("updates state keyed by alias only — no buffer association touched", function()
      local before = vim.b.rummy_run
      dispatch({ method = "run/state", params = make_state() })
      assert.are.equals(before, vim.b.rummy_run)
      assert.are.equals("xpro", state.get_model_display(RUN))
    end)

    it("run/proposal with ask_user triggers vim.ui.select", function()
      local select_called = false
      vim.ui.select = function(items, opts, on_choice)
        select_called = true
        on_choice(items[1])
      end

      dispatch({
        method = "run/proposal",
        params = {
          run = "test_run",
          proposed = {
            {
              path = "log://turn_1/ask_user/1",
              attributes = {
                action = "ask_user",
                question = "Pick a style",
                options = {
                  { label = "Haiku", description = "Short poem" },
                  { label = "Limerick", description = "Funny verse" },
                },
              },
            },
          },
        },
      })

      assert.is_true(select_called)
    end)

    it("run/proposal with set queues diff proposal", function()
      dispatch({
        method = "run/proposal",
        params = {
          run = "test_run",
          proposed = {
            {
              path = "log://turn_1/set/test_lua",
              attributes = {
                action = "set",
                path = "test.lua",
                patch = "--- a/test.lua\n+++ b/test.lua\n@@ -1,1 +1,1 @@\n-old\n+new\n",
              },
            },
          },
        },
      })

      assert.is_true(diff.pending_count() > 0)
    end)

    it("run/proposal with null patch auto-rejects via set state=cancelled", function()
      dispatch({
        method = "run/proposal",
        params = {
          run = "test_run",
          proposed = {
            {
              path = "log://turn_1/set/test_lua",
              attributes = { action = "set", path = "test.lua", patch = vim.NIL },
            },
          },
        },
      })

      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("cancelled", msg.params.state)
      assert.are.equals("log://turn_1/set/test_lua", msg.params.path)
    end)

    it("run/proposal with env triggers command execution", function()
      vim.ui.input = function(opts, on_confirm)
        on_confirm("")
      end
      vim.fn.system = function() return "output text\n" end
      diff.set_yolo(false)

      dispatch({
        method = "run/proposal",
        params = {
          run = "test_run",
          proposed = {
            {
              path = "log://turn_1/env/1",
              attributes = { action = "env", command = "echo hello" },
            },
          },
        },
      })

      local msg = last_sent()
      assert.are.equals("set", msg.method)
      assert.are.equals("resolved", msg.params.state)
    end)

    it("two runs don't clobber each other", function()
      dispatch({
        method = "run/state",
        params = make_state({ run = "run-a", status = 200, telemetry = { modelAlias = "model-a", cost = 0.01 } }),
      })
      dispatch({
        method = "run/state",
        params = make_state({ run = "run-b", status = 102, telemetry = { modelAlias = "model-b", cost = 0.05 } }),
      })

      assert.are.equals(200, state.get_run_status("run-a"))
      assert.are.equals(102, state.get_run_status("run-b"))
      assert.is_near(0.01, state.get_run_cost("run-a"), 0.001)
      assert.is_near(0.05, state.get_run_cost("run-b"), 0.001)
      assert.are.equals("model-a", state.get_model_display("run-a"))
      assert.are.equals("model-b", state.get_model_display("run-b"))
    end)

    it("terminal status (>=200) not overwritten by mid-turn status", function()
      dispatch({
        method = "run/state",
        params = make_state({ status = 200 }),
      })
      assert.are.equals(200, state.get_run_status(RUN))
      -- A subsequent mid-turn status should not overwrite
      dispatch({
        method = "run/state",
        params = make_state({ status = 102 }),
      })
      assert.are.equals(200, state.get_run_status(RUN))
    end)

    -- Winbar was only ever updated from run/progress. A terminal
    -- run/state left it showing the last ◉/◌ icon, giving the
    -- "still waiting" appearance even after the run hit 499/200.
    it("terminal run/state refreshes the run-tab winbar", function()
      local run_tab = require("rummy.run_tab")
      local calls = {}
      local orig = run_tab.update_status
      run_tab.update_status = function(alias, status, turn)
        table.insert(calls, { alias = alias, status = status, turn = turn })
      end
      dispatch({
        method = "run/state",
        params = make_state({ status = 499, turn = 23 }),
      })
      run_tab.update_status = orig
      assert.is_true(#calls >= 1, "run_tab.update_status called at least once")
      local last = calls[#calls]
      assert.are.equals(RUN, last.alias)
      assert.are.equals(499, last.status)
      assert.are.equals(23, last.turn)
    end)

    it("mid-turn run/state also refreshes the winbar (keeps it authoritative)", function()
      local run_tab = require("rummy.run_tab")
      local calls = {}
      local orig = run_tab.update_status
      run_tab.update_status = function(alias, status, turn)
        table.insert(calls, { alias = alias, status = status, turn = turn })
      end
      dispatch({
        method = "run/state",
        params = make_state({ status = 102, turn = 5 }),
      })
      run_tab.update_status = orig
      assert.is_true(#calls >= 1)
      assert.are.equals(102, calls[#calls].status)
    end)

    -- After terminal, iterating history and re-echoing every <update>
    -- body to the HUD leaves the final HUD line as "◉ Searching for…"
    -- — an active-looking prefix on stale text. Skip the echo loop on
    -- terminal states; close_document + statusline ✗ are sufficient.
    it("terminal run/state does not re-echo history updates to HUD", function()
      local hud = require("rummy.hud")
      local shown = {}
      local orig = hud.show
      hud.show = function(text) table.insert(shown, text) end
      dispatch({
        method = "run/state",
        params = make_state({
          status = 499,
          turn = 23,
          history = {
            { attributes = { action = "update" }, body = "Searching for lakes in Orange County, Indiana" },
            { attributes = { action = "update" }, body = "Searching more" },
          },
        }),
      })
      hud.show = orig
      for _, text in ipairs(shown) do
        assert.is_nil(
          text:match("^◉ "),
          "no '◉ ...' active-looking HUD line on terminal; got: " .. tostring(text)
        )
      end
    end)

    it("mid-turn run/state DOES echo history updates to HUD (existing behavior preserved)", function()
      local hud = require("rummy.hud")
      local shown = {}
      local orig = hud.show
      hud.show = function(text) table.insert(shown, text) end
      dispatch({
        method = "run/state",
        params = make_state({
          status = 102,
          turn = 5,
          history = {
            { attributes = { action = "update" }, body = "Searching for rivers" },
          },
        }),
      })
      hud.show = orig
      local found = false
      for _, text in ipairs(shown) do
        if text:match("^◉ ") then
          found = true
          break
        end
      end
      assert.is_true(found, "mid-turn still echoes update HUD so active progress reads correctly")
    end)

    it("run/proposal parses JSON string attributes", function()
      dispatch({
        method = "run/proposal",
        params = {
          run = "test_run",
          proposed = {
            {
              path = "log://turn_1/set/json_test",
              attributes = '{"action":"set","path":"test.lua","patch":"--- a/test.lua\\n+++ b/test.lua\\n@@ -1,1 +1,1 @@\\n-old\\n+new\\n"}',
            },
          },
        },
      })
      assert.is_true(diff.pending_count() > 0)
    end)
  end)

  -- ── run/progress ────────────────────────────────────────────────────

  describe("run/progress", function()
    it("thinking status updates run_status", function()
      dispatch({ method = "run/progress", params = { run = RUN, status = "thinking", turn = 1 } })
      assert.are.equals("thinking", state.get_run_status(RUN))
    end)

    it("processing status updates run_status", function()
      dispatch({ method = "run/progress", params = { run = RUN, status = "processing", turn = 2 } })
      assert.are.equals("processing", state.get_run_status(RUN))
    end)

    it("null model fields do not crash and display unchanged", function()
      local before = state.get_model_display(RUN)
      assert.has_no.errors(function()
        dispatch({ method = "run/progress", params = { run = RUN, status = "thinking", model = vim.NIL } })
      end)
      assert.are.equals(before, state.get_model_display(RUN))
    end)

    it("turn sequence tracked from progress", function()
      dispatch({ method = "run/progress", params = { run = RUN, status = "thinking", turn = 5 } })
      assert.are.equals(5, state.get_run_turn(RUN))
    end)

    it("progress does not crash with model info", function()
      assert.has_no.errors(function()
        dispatch({ method = "run/progress", params = { run = RUN, status = "thinking", model = { alias = "opus-5" } } })
      end)
    end)

    it("progress updates are keyed by alias — no buffer association", function()
      local before = vim.b.rummy_run
      dispatch({ method = "run/progress", params = { run = RUN, status = "thinking", turn = 1 } })
      assert.are.equals(before, vim.b.rummy_run)
      assert.are.equals("thinking", state.get_run_status(RUN))
    end)
  end)

  -- ── Error resilience ────────────────────────────────────────────────

  describe("error resilience", function()
    it("empty run/state params does not crash", function()
      assert.has_no.errors(function()
        dispatch({ method = "run/state", params = {} })
      end)
    end)

    it("empty params does not crash for run/progress", function()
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

    it("run/state with vim.NIL telemetry does not crash", function()
      assert.has_no.errors(function()
        dispatch({
          method = "run/state",
          params = make_state({ telemetry = vim.NIL }),
        })
      end)
    end)

    it("run/progress with no status defaults to thinking", function()
      dispatch({ method = "run/progress", params = { run = RUN } })
      assert.are.equals("thinking", state.get_run_status(RUN))
    end)
  end)
end)
