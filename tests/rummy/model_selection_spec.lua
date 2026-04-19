local rummy = require("rummy")
local client = require("rummy.client")

describe("model selection", function()
  before_each(function()
    rummy.setup()
    rummy.apply_default_keymaps()
  end)

  -- Unit: get_available_models returns the cached table
  it("exposes available_models via accessor", function()
    local models = client.get_available_models()
    assert.is_not_nil(models)
    assert.are.equals("table", type(models))
  end)

  -- Unit: RummyModel command is registered (not RummyModels)
  it("registers RummyModel command", function()
    local cmds = vim.api.nvim_get_commands({})
    assert.is_not_nil(cmds.RummyModel)
  end)

  it("does not register the old RummyModels command", function()
    local cmds = vim.api.nvim_get_commands({})
    assert.is_nil(cmds.RummyModels)
  end)

  -- Unit: AI/model subcommand routes correctly
  it("routes AI/model to RummyModel without error", function()
    -- Stub vim.ui.select to prevent interactive prompt
    local original_select = vim.ui.select
    local select_called = false
    vim.ui.select = function(items, opts, on_choice)
      select_called = true
      on_choice(nil)
    end

    -- Stub client.send to prevent actual RPC
    local original_send = client.send
    local sent_method = nil
    client.send = function(method, params)
      sent_method = method
    end

    assert.has_no.errors(function()
      vim.cmd("AI /model")
    end)

    vim.ui.select = original_select
    client.send = original_send
  end)

  -- Integration: RummyModel with empty model list sends getModels RPC.
  -- Buffer-per-run: RummyModel needs a valid run context (either an
  -- existing buffer-local run to hot-swap, or a real buffer to attach
  -- to). We pretend the test buffer is associated with an existing run.
  it("sends getModels when cache is empty", function()
    vim.b.rummy_run = "test_run"
    client.set_run_model("test_run", "existing_model")

    local original_send = client.send
    local sent_method = nil
    client.send = function(method, params)
      sent_method = method
    end

    -- Stub vim.wait to return false immediately (simulating timeout)
    local original_wait = vim.wait
    vim.wait = function(timeout, condition, interval)
      return false
    end

    -- Capture notification
    local notified_msg = nil
    local original_notify = vim.notify
    vim.notify = function(msg, level)
      notified_msg = msg
    end

    assert.has_no.errors(function()
      vim.cmd("RummyModel")
    end)

    assert.are.equals("getModels", sent_method)
    assert.is_not_nil(notified_msg)
    assert.is_not_nil(notified_msg:match("No models available"))

    vim.b.rummy_run = nil
    vim.wait = original_wait
    vim.notify = original_notify
    client.send = original_send
  end)

  -- Integration: Keymap points to RummyModel
  it("maps <leader>am to RummyModel", function()
    local map = vim.fn.mapcheck("<leader>am", "n")
    assert.is_not_nil(map)
    assert.are_not.equals("", map)
    assert.is_not_nil(map:match("RummyModel"))
  end)
end)
