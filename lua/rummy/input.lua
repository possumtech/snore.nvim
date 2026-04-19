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

  -- Prefix picks mode (ask vs. act). Default is act.
  local mode = "act"
  if text:sub(1, 2) == "? " then
    mode = "ask"
    text = text:sub(3)
  elseif text:sub(1, 2) == ": " then
    mode = "act"
    text = text:sub(3)
  end

  -- Input buffer's run is baked into create(): the buffer name is
  -- rummy://input/<alias> and run_alias was captured at creation.
  -- No fallback; if we don't have it here something is wired wrong.
  local run = run_alias
  if not run then
    client.notify("No active run", vim.log.levels.WARN)
    return
  end
  local mdl = model or client.get_run_model(run)

  -- 2.0.0: ask/act are a `set` on run://<alias> with the prompt in body
  -- and mode in attributes. Existing run + body = continuation inject.
  local attrs = { mode = mode }
  if mdl then attrs.model = mdl end
  client.send("set", {
    path = "run://" .. run,
    body = text,
    attributes = attrs,
  })

  -- Clear the input buffer
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
end

return M
