local rummy = require("rummy")
local client = require("rummy.client")

rummy.setup()

local raw_lines = {}
local original_notify = vim.notify
vim.notify = function(msg, level)
  if tostring(msg):match("Rummy RAW:") then
    table.insert(raw_lines, msg)
  end
end

-- Wait for init
client.init_project()
vim.wait(3000, function() return client.is_initialized end)

client.send("discover", {})
client.send("ask", { prompt = "What is 2+2?" })

print("Waiting for packets...")
-- 1 for INIT response
-- 1 for DISCOVER response
-- 1 for ASK status (lightweight)
-- 1 for run/step/completed (notification)
vim.wait(15000, function()
  return #raw_lines >= 5
end)

for i, line in ipairs(raw_lines) do
  print(string.format("Packet %d: %s", i, line))
end

vim.cmd("qa!")
