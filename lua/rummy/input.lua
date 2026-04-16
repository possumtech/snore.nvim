-- Input buffer for chat-style interaction within a run tab.
-- Anchored at the bottom of the run tab. Normal <CR> submits.

local M = {}
local client = require("rummy.client")

local INPUT_HEIGHT = 1

M.create = function(run_alias, model)
  vim.cmd("botright " .. INPUT_HEIGHT .. "split")
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)

  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_buf_set_name(buf, "rummy://input/" .. run_alias)
  vim.api.nvim_win_set_buf(win, buf)

  vim.api.nvim_set_option_value("wrap", true, { win = win })
  vim.api.nvim_set_option_value("winfixheight", true, { win = win })
  vim.api.nvim_set_option_value("number", false, { win = win })
  vim.api.nvim_set_option_value("relativenumber", false, { win = win })
  vim.api.nvim_set_option_value("signcolumn", "no", { win = win })
  vim.api.nvim_set_option_value("cursorline", true, { win = win })

  vim.keymap.set("n", "<CR>", function()
    M.submit(buf, run_alias, model)
  end, { buffer = buf, silent = true })

  return buf
end

M.submit = function(buf, run_alias, model)
  if not vim.api.nvim_buf_is_valid(buf) then return end

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local text = vim.fn.trim(table.concat(lines, "\n"))
  if text == "" then return end

  -- Detect mode from prefix
  local method = "act"
  if text:sub(1, 2) == "? " then
    method = "ask"
    text = text:sub(3)
  elseif text:sub(1, 2) == ": " then
    method = "act"
    text = text:sub(3)
  end

  -- Send
  local run = run_alias or client.get_current_run()
  local mdl = model or client.get_run_model()
  if not run then
    client.notify("No active run", vim.log.levels.WARN)
    return
  end

  local params = { prompt = text, run = run }
  if mdl then params.model = mdl end
  client.send(method, params)

  -- Clear the input buffer
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
end

return M
