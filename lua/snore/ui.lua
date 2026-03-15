local M = {}
local client = require("snore.client")

local win_id = nil
local bufnr = nil

M.toggle = function()
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_close(win_id, true)
    win_id = nil
    return
  end
  client.send_async({ action = "toggle" })
end

M.display = function(text)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_option(bufnr, "buftype", "nofile")
    vim.api.nvim_buf_set_option(bufnr, "swapfile", false)
  end

  local lines = vim.split(text or "", "\n")
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)

  if not win_id or not vim.api.nvim_win_is_valid(win_id) then
    local width = math.floor(vim.o.columns * 0.8)
    local height = math.floor(vim.o.lines * 0.8)
    local row = math.floor((vim.o.lines - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)

    win_id = vim.api.nvim_open_win(bufnr, true, {
      relative = "editor",
      width = width,
      height = height,
      row = row,
      col = col,
      style = "minimal",
      border = "rounded",
    })
  end
end

M.ask = function(prompt)
  client.send_async({ action = "ask", prompt = prompt })
end

M.act = function(prompt)
  client.send_async({ action = "act", prompt = prompt })
end

M.run = function(cmd)
  client.send_async({ action = "run", cmd = cmd })
end

return M
