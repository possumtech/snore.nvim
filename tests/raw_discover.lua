local client = require("rummy.client")
local Job = require("plenary.job")

-- We'll start a fresh background job and intercept its stdout
local script_path = vim.fn.fnamemodify(debug.getinfo(client.send).source:sub(2), ":h") .. "/background_client.lua"
local results = {}

local job = Job:new({
    command = vim.v.progpath,
    args = { "--headless", "-u", "NONE", "--noplugin", "-c", "luafile " .. script_path },
    on_stdout = function(_, line)
        if line and line ~= "" then
            table.insert(results, line)
        end
    end,
})

job:start()

-- Give it a moment to start and send init
local path = vim.fn.getcwd()
local init = vim.json.encode({
    jsonrpc = "2.0",
    id = "init-1",
    method = "init",
    params = { projectPath = path, projectName = "discovery-test" }
})
job:send(init .. "\n")

vim.wait(2000)

-- Send discover
local discover = vim.json.encode({
    jsonrpc = "2.0",
    id = "discover-1",
    method = "discover",
    params = {}
})
job:send(discover .. "\n")

print("Waiting for discovery...")
vim.wait(3000, function()
    for _, res in ipairs(results) do
        if res:match("discover%-1") then return true end
    end
    return false
end)

print("--- RAW DISCOVERY PACKETS ---")
for _, res in ipairs(results) do
    print(res)
end
print("-----------------------------")

job:shutdown()
vim.cmd("qa!")
