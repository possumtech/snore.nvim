local rummy = require("rummy")
local ui = require("rummy.ui")

rummy.setup()
ui.ask("Return a very brief message about the capital of Kenya.")

-- Wait for the server to respond and the UI to render
vim.wait(10000, function()
  local bufnr = vim.fn.bufnr("Rummy History")
  if bufnr == -1 then return false end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local text = table.concat(lines, "\n")
  return text:match("Nairobi")
end)

local bufnr = vim.fn.bufnr("Rummy History")
local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
print("--- BUFFER DUMP ---")
print(table.concat(lines, "\n"))
print("--- END DUMP ---")

-- Check for context
local text = table.concat(lines, "\n")
if text:match("### CONTEXT") then
  print("SUCCESS: CONTEXT FOUND")
else
  print("FAILURE: CONTEXT MISSING")
end

vim.cmd("qall!")
