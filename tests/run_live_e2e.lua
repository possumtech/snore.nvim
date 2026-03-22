vim.cmd("set runtimepath+=.")
local plenary_dir = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.cmd("set runtimepath+=" .. plenary_dir)

require("rummy").setup()
require("rummy").apply_default_keymaps()

print("Triggering AI request...")
-- Use pcall to catch immediate synchronous errors
local ok, err = pcall(function()
  vim.cmd("AI? What is the capital of France?")
end)

if not ok then
  print("IMMEDIATE CRASH: " .. tostring(err))
  os.exit(1)
end

print("Waiting for response...")
local success = vim.wait(5000, function()
  local bufnr = vim.fn.bufnr("Rummy History")
  if bufnr == -1 then return false end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local text = table.concat(lines, "\n")
  -- Check for new section headers OR the presence of model-specific tags
  if text:match("### SUMMARY") or text:match("### REMARK") or text:match("<known>") then return true end
  return false
end, 100)

local messages = vim.fn.execute("messages")
print("--- MESSAGES ---")
print(messages)
print("----------------")

local bufnr = vim.fn.bufnr("Rummy History")
if bufnr ~= -1 then
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  print("--- BUFFER ---")
  for i, l in ipairs(lines) do print(i, l) end
  print("--------------")
else
  print("BUFFER NOT FOUND")
end

if messages:match("Error") or not success then
  print("TEST FAILED")
  os.exit(1)
end

print("TEST PASSED")
os.exit(0)
