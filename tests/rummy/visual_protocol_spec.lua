local rummy = require("rummy")
local client = require("rummy.client")

describe("rummy visual protocol integration", function()
  local last_packet = nil
  local original_send = client.send
  local original_system = vim.fn.system
  local original_input = vim.ui.input

  before_each(function()
    rummy.setup()
    client.is_initialized = true
    client.send = function(method, params)
      last_packet = { method = method, params = params }
    end
    vim.fn.system = function(cmd) return "Output of " .. cmd end
    vim.ui.input = function(opts, on_confirm) on_confirm("Test Message") end
  end)

  after_each(function()
    client.send = original_send
    client.is_initialized = false
    vim.fn.system = original_system
    vim.ui.input = original_input
  end)

  it("wraps :AI? (Ask) with visual selection and annotation", function()
    -- Mocking selection behavior
    local selection = require("rummy.selection")
    selection.get_selection = function()
      return '<selection file="test.lua" r1="1" c1="1" r2="1" c2="4">text</selection>'
    end

    -- Must pass range to trigger selection logic if not in visual mode
    vim.cmd("1,1RummyAsk Explain this")

    assert.is_not_nil(last_packet, "Should have sent a packet")
    assert.are.equals("ask", last_packet.method)
    assert.is_not_nil(last_packet.params.prompt:match("<selection.-text</selection>Explain this"))
    assert.is_not_nil(last_packet.params.projectBufferFiles, "Should include projectBufferFiles")
  end)

  it("handles :AI! (Run) with annotation + selection as params", function()
    require("rummy.selection").get_selection = function()
      return '<selection file="test.lua" r1="1" c1="1" r2="1" c2="4">\nselection_text\n</selection>'
    end

    -- Run "echo" with range
    vim.cmd("1,1RummyRun echo")

    -- Verify final packet sent to server after local execution
    assert.is_not_nil(last_packet, "Should have sent a packet")
    assert.are.equals("run", last_packet.method)
    assert.is_not_nil(last_packet.params.prompt:match('<selection command="echo">'))
    assert.is_not_nil(last_packet.params.prompt:match("Output of echo selection_text"))
    assert.is_not_nil(last_packet.params.prompt:match("Test Message"))
  end)

  it("handles :AI! (Run) with selection as command when no annotation", function()
    require("rummy.selection").get_selection = function()
      return '<selection file="test.lua" r1="1" c1="1" r2="1" c2="4">\nls\n</selection>'
    end

    -- Run without args, with range
    vim.cmd("1,1RummyRun")

    assert.is_not_nil(last_packet, "Should have sent a packet")
    assert.are.equals("run", last_packet.method)
    assert.is_not_nil(last_packet.params.prompt:match('<selection command="ls">'))
    assert.is_not_nil(last_packet.params.prompt:match("Output of ls"))
  end)
end)
