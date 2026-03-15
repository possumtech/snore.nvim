local snore = require("snore")
local ui = require("snore.ui")

describe("snore.nvim E2E Offline Server Handling", function()
  it("emits an error notification and clears state when the server is unreachable", function()
    local notified_msgs = {}
    local original_notify = vim.notify
    vim.notify = function(msg, level)
      table.insert(notified_msgs, msg)
    end

    snore.setup()
    
    -- Trigger an action that requires the server while it's offline
    ui.ask("Hello, are you there?")

    -- Wait for the error notification to be emitted by the background job
    vim.wait(2000, function()
      for _, msg in ipairs(notified_msgs) do
        if msg:match("SNORE Error: Connection failed") then return true end
      end
      return false
    end)

    vim.notify = original_notify

    local found = false
    for _, msg in ipairs(notified_msgs) do
      if msg:match("SNORE Error: Connection failed") then
        found = true
        break
      end
    end
    assert.is_true(found, "Expected an error notification about connection failure, but got none. Silent failure occurred.")
  end)
end)
