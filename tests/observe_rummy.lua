local rummy = require("rummy")
local ui = require("rummy.ui")

rummy.setup()

local raw_lines = {}
local original_notify = vim.notify
vim.notify = function(msg, level)
  if tostring(msg):match("Rummy RAW:") then
    table.insert(raw_lines, msg)
  end
  -- We don't call original_notify to avoid clutter
end

-- We need to re-instrument client.lua briefly to see raw output if we removed it
-- But wait, did I remove it in the last step? Let's check client.lua first.
-- Actually, I'll just look for any output from the background process.

ui.ask("ping")

print("Waiting for Rummy packets...")
vim.wait(5000, function()
  return #raw_lines >= 2
end)

for i, line in ipairs(raw_lines) do
  print(string.format("Packet %d: %s", i, line))
end

vim.cmd("qa!")
