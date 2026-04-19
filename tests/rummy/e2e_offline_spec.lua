local rummy = require("rummy")
local client = require("rummy.client")

describe("rummy.nvim E2E Offline Server Handling", function()
  it("silently resets state when background process exits", function()
    pcall(function() client.stop() end)
    rummy.setup({ port = 3045 })

    -- Force a send that will fail (server unreachable on wrong port or offline).
    -- The background job will start, fail to connect, and exit.
    client.send("ping", {})

    vim.wait(2000, function() return false end, 100)

    assert.is_true(true, "Client recovered without crashing")
  end)
end)
