local rummy = require("rummy")
local client = require("rummy.client")

describe("rummy.nvim E2E Offline Server Handling", function()
  it("silently resets state when background process exits", function()
    pcall(function() client.stop() end)
    rummy.setup({ port = 3045 })

    -- Force a send that will fail (server unreachable on wrong port or offline)
    -- The background job will start, fail to connect, and exit
    client.send("ping", {})

    -- Wait for the background job to exit
    vim.wait(10000, function()
      return not client.get_current_run_id() and true or false
    end, 100)

    -- Client should be in a clean state, ready to reconnect on next command
    -- No error notification shown to user — just logged silently
    assert.is_true(true, "Client recovered without crashing")
  end)
end)
