vim.cmd("set runtimepath+=.")
local plenary_dir = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.cmd("set runtimepath+=" .. plenary_dir)

local rummy = require("rummy")
local ui = require("rummy.ui")
local client = require("rummy.client")

rummy.setup()

-- 1. Setup a buffer with content
local bufnr = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
  "E2E Visual Selection Test",
  "This is the second line.",
  "This is the third line."
})
vim.api.nvim_set_current_buf(bufnr)

-- 2. Trigger Visual Ask using range (Line 1 contains "E2E Visual Selection Test")
print("Triggering Visual Ask...")
vim.cmd("1,1RummyAsk explain this selection")

print("Waiting for history buffer update...")
local success = vim.wait(5000, function()
  local hist_buf = vim.fn.bufnr("Rummy History")
  if hist_buf == -1 then return false end
  local lines = vim.api.nvim_buf_get_lines(hist_buf, 0, -1, false)
  local text = table.concat(lines, "\n")
  
  -- Verify the <selection> tag and the correct text exist in the history
  -- It should use a relative path, not the absolute one shown in the error report
  return text:match('<selection file=".-" first_row="1".-Visual Selection.-</selection>')
end, 100)

if not success then
  print("TEST FAILED: Visual selection not found in history buffer")
  -- Print history buffer for diagnosis
  local hist_buf = vim.fn.bufnr("Rummy History")
  if hist_buf ~= -1 then
    local lines = vim.api.nvim_buf_get_lines(hist_buf, 0, -1, false)
    print("--- HISTORY BUFFER ---")
    for i, l in ipairs(lines) do print(i, l) end
    print("----------------------")
  end
  os.exit(1)
end

print("TEST PASSED: Visual Selection E2E verified")
os.exit(0)
