local rummy = require("rummy")
local client = require("rummy.client")

-- Mock notify to capture output
local results = {}
local original_notify = vim.notify
vim.notify = function(msg, level)
    table.insert(results, msg)
    original_notify(msg, level)
end

-- Wait for init
client.init_project()
vim.wait(2000, function() return client.is_initialized end)

print("Sending discover...")
client.send("discover", {})

vim.wait(3000, function()
    for _, msg in ipairs(results) do
        if msg:match("Rummy RAW:") or msg:match("Rummy:") then
            return true
        end
    end
    return false
end)

print("--- DISCOVERY RESULTS ---")
for _, res in ipairs(results) do
    print(res)
end
print("-------------------------")

vim.cmd("qa!")
