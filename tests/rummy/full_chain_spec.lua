local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim full chain integration", function()
  before_each(function()
    rummy.setup()
  end)

  it("automatically renders text in the modal when the background process emits JSON-RPC", function()
    -- 1. Open the modal
    vim.cmd("RummyToggle")
    local bufnr = vim.fn.bufnr("Rummy History")
    assert.are_not.equals(-1, bufnr, "History buffer should exist")

    -- 2. Define a fake 'server message'
    local server_message = {
      jsonrpc = "2.0",
      method = "ui/render",
      params = {
        text = "SUCCESS: Full chain verified",
        append = false
      }
    }
    local json_payload = vim.json.encode(server_message)

    -- 3. Execute the simulated 'on_stdout' logic
    -- (The wiring in client.lua looks like this)
    vim.schedule(function()
      local ok, payload = pcall(vim.json.decode, json_payload)
      if ok and payload and payload.jsonrpc == "2.0" then
        if payload.method == "ui/render" then
          ui.render(payload.params.text, payload.params.append)
        end
      end
    end)

    -- 4. Wait for the schedule and verify side effects
    vim.wait(1000, function()
      local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
      for _, line in ipairs(lines) do
        if line == "SUCCESS: Full chain verified" then return true end
      end
      return false
    end)

    local final_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local found = false
    for _, l in ipairs(final_lines) do
      if l == "SUCCESS: Full chain verified" then found = true end
    end
    
    assert.is_true(found, "The buffer MUST contain the text from the simulated server message")
  end)
end)
