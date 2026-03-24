vim.cmd("set runtimepath+=.")
local plenary_dir = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.cmd("set runtimepath+=" .. plenary_dir)

local rummy = require("rummy")
local client = require("rummy.client")
local ui = require("rummy.ui")

rummy.setup()
rummy.apply_default_keymaps()

print("Triggering AI request...")
vim.cmd("AI? What is the capital of France?")

print("Waiting for response...")
local success = vim.wait(30000, function()
  local bufnr = vim.fn.bufnr("Rummy History")
  if bufnr == -1 then return false end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local text = table.concat(lines, "\n")
  local model_name = client.get_model_display()
  -- If we see SUMMARY and we have a model name other than Rummy, we're likely good
  return text:match("### SUMMARY") and model_name ~= "Rummy"
end, 100)

if not success then
  print("TIMEOUT: Response or sections not found")
  os.exit(1)
end

-- Give a small moment for UI to settle
vim.wait(500)

-- Headless capture of status/title is unreliable.
-- Directly assert internal state.
local model_name = client.get_model_display()
print("Model name in client: " .. tostring(model_name))
if model_name == "opusqwen" then
  status_ok = true
end

-- Ensure window is open for title check
if not win_id then
  ui.toggle()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(buf):match("Rummy History$") then
      win_id = win
      break
    end
  end
end

local title_ok = false
if win_id then
  local config = vim.api.nvim_win_get_config(win_id)
  local title = ""
  if type(config.title) == "table" then
    for _, part in ipairs(config.title) do
      if type(part) == "table" then title = title .. part[1] else title = title .. tostring(part) end
    end
  else
    title = tostring(config.title)
  end
  print("Window title: '" .. title .. "'")
  if title:match(model_name) or title:match("opusqwen") then
    title_ok = true
  end
end

-- 3. Verify Turn 0 is present
local bufnr = vim.fn.bufnr("Rummy History")
local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
local turn_0_ok = false
for _, line in ipairs(lines) do
  if line:match("## Turn: 0") then
    turn_0_ok = true
    break
  end
end

print("--- AUDIT ---")
print("Status Echo OK: " .. tostring(status_ok))
print("Title OK: " .. tostring(title_ok))
print("Turn 0 OK: " .. tostring(turn_0_ok))
print("--- BUFFER CONTENT ---")
for i, l in ipairs(lines) do print(i, l) end
print("--------------")

if not status_ok or not title_ok or not turn_0_ok then
  print("TEST FAILED")
  os.exit(1)
end

print("TEST PASSED")
os.exit(0)
