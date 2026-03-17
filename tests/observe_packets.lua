local snore = require("snore")
local ui = require("snore.ui")

snore.setup()

local raw_lines = {}
local original_notify = vim.notify
vim.notify = function(msg, level)
  if tostring(msg):match("Rummy RAW:") then
    table.insert(raw_lines, msg)
  end
  original_notify(msg, level)
end

ui.ask("ping")

print("Waiting for packets...")
vim.wait(5000, function()
  return #raw_lines >= 2 -- init + response
end)

for i, line in ipairs(raw_lines) do
  print(string.format("Packet %d: %s", i, line))
end

vim.cmd("qa!")
