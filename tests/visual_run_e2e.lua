vim.cmd("set runtimepath+=.")
local plenary_dir = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.cmd("set runtimepath+=" .. plenary_dir)

local rummy = require("rummy")
local client = require("rummy.client")

rummy.setup()

-- Mock input to simulate the follow-up message
vim.ui.input = function(opts, on_confirm)
  print("Mock Input Prompt: " .. opts.prompt)
  on_confirm("Verified output")
end

local bufnr = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "echo 'hello world'" })
vim.api.nvim_set_current_buf(bufnr)

print("Triggering Visual Run (Selection as Command)...")
-- Line 1 is "echo 'hello world'"
vim.cmd("1,1RummyRun")

print("Waiting for history update...")
local success = vim.wait(5000, function()
  local hist_buf = vim.fn.bufnr("Rummy History")
  if hist_buf == -1 then return false end
  local text = table.concat(vim.api.nvim_buf_get_lines(hist_buf, 0, -1, false), "\n")
  
  -- Verify the packet structure in the ACT section of the history
  -- It should contain the <selection command="..."> tag with the output and the message
  return text:match('<selection command="echo.-">.-hello world.-</selection>Verified output')
end, 100)

if not success then
  print("TEST FAILED: Visual Run protocol not found in history")
  local hist_buf = vim.fn.bufnr("Rummy History")
  if hist_buf ~= -1 then
    local lines = vim.api.nvim_buf_get_lines(hist_buf, 0, -1, false)
    print("--- HISTORY BUFFER ---")
    for i, l in ipairs(lines) do print(i, l) end
    print("----------------------")
  end
  os.exit(1)
end

print("TEST PASSED: Visual Run E2E verified")
os.exit(0)
