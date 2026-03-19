local client = require("rummy.client")
local ui = require("rummy.ui")

-- Trigger a live request
print("Sending live request to server...")
client.send("ask", { prompt = "What is the capital of France?", activeFiles = {} })

-- Wait for response
vim.defer_fn(function()
    local bufnr = vim.fn.bufnr("Rummy History")
    if bufnr == -1 then
        print("Error: Rummy History buffer not found.")
        os.exit(1)
    end

    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    print("\n--- LIVE BUFFER AUDIT ---")
    for i, line in ipairs(lines) do
        print(string.format("%2d: %s", i, line))
    end
    print("--- END AUDIT ---\n")
    
    -- Check logs for raw XML
    print("Check /tmp/rummy_background.log for raw turnXml payloads.")
    os.exit(0)
end, 5000)
