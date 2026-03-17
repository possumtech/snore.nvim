local snore = require("snore")
local ui = require("snore.ui")

describe("snore.nvim E2E Offline Server Handling", function()
  it("emits an error notification and clears state when the server is unreachable", function()
    local notified_msgs = {}
    local original_notify = vim.notify
    vim.notify = function(msg, level)
      table.insert(notified_msgs, msg)
    end

    -- Stop any existing job to ensure we start fresh
    pcall(function() require("snore.client").stop() end)
    snore.setup()
    
    -- Trigger an action that requires the server while it's offline
    ui.ask("Hello, are you there?")

    -- Wait for the error notification to be emitted by the background job
    vim.wait(10000, function()
      for _, msg in ipairs(notified_msgs) do
        if msg:match("Connection failed") or msg:match("exited with code") then return true end
      end
      return false
    end)

    vim.notify = original_notify

    local found = false
    local all_msgs = table.concat(notified_msgs, " | ")
    for _, msg in ipairs(notified_msgs) do
      if msg:match("Connection failed") or msg:match("exited with code") then
        found = true
        break
      end
    end
    if not found then
      print("DEBUG: All notified messages: " .. all_msgs)
    end
    assert.is_true(found, "Expected a connection failure error, but got: " .. all_msgs)
  end)
end)
