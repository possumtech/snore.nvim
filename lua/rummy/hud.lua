local M = {}
local client = require("rummy.client")

local ns_id = vim.api.nvim_create_namespace("rummy_hud")
local hud_win = nil
local hud_buf = nil
local hud_timer = nil
local HUD_DURATION_MS = 3000

-- Signs for file visibility
local sign_group = "RummySigns"

M.setup_highlights = function()
  local function hl(name, opts)
    opts.default = true
    vim.api.nvim_set_hl(0, name, opts)
  end
  hl("RummySignActive", { fg = "#88cc88" })
  hl("RummySignReadOnly", { fg = "#88aacc" })
  hl("RummySignIgnored", { fg = "#cc8888" })
  hl("RummySignMappable", { fg = "#666666" })
  hl("RummyHudBorder", { fg = "#444444" })
  hl("RummyHudText", { fg = "#aaaaaa", bg = "#1a1a1a" })
  hl("RummyVirtualText", { fg = "#555555", italic = true })

  vim.fn.sign_define("RummyActive", { text = "▌", texthl = "RummySignActive" })
  vim.fn.sign_define("RummyReadOnly", { text = "▌", texthl = "RummySignReadOnly" })
  vim.fn.sign_define("RummyIgnored", { text = "▌", texthl = "RummySignIgnored" })
  vim.fn.sign_define("RummyMappable", { text = "▌", texthl = "RummySignMappable" })
end

-- Place a visibility sign on a buffer
M.set_sign = function(bufnr, visibility)
  vim.fn.sign_unplace(sign_group, { buffer = bufnr })
  local sign_name = ({
    active = "RummyActive",
    read_only = "RummyReadOnly",
    ignored = "RummyIgnored",
    mappable = "RummyMappable",
  })[visibility]
  if sign_name then
    vim.fn.sign_place(0, sign_group, sign_name, bufnr, { lnum = 1 })
  end
end

-- Set sign on current buffer by visibility name
M.mark_buffer = function(visibility, bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  M.set_sign(bufnr, visibility)
end

-- HUD popup: small floating window, bottom-right, auto-dismiss
local function close_hud()
  if hud_timer then
    hud_timer:stop()
    hud_timer:close()
    hud_timer = nil
  end
  if hud_win and vim.api.nvim_win_is_valid(hud_win) then
    vim.api.nvim_win_close(hud_win, true)
  end
  if hud_buf and vim.api.nvim_buf_is_valid(hud_buf) then
    vim.api.nvim_buf_delete(hud_buf, { force = true })
  end
  hud_win = nil
  hud_buf = nil
end

M.show = function(text, duration_ms)
  close_hud()
  if not text or text == "" then return end

  duration_ms = duration_ms or HUD_DURATION_MS
  local max_width = 40
  if #text > max_width then text = text:sub(1, max_width - 1) .. "…" end

  hud_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(hud_buf, 0, -1, false, { " " .. text .. " " })
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = hud_buf })

  local width = #text + 2
  local row = vim.o.lines - 4
  local col = vim.o.columns - width - 2

  hud_win = vim.api.nvim_open_win(hud_buf, false, {
    relative = "editor",
    width = width,
    height = 1,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    focusable = false,
    noautocmd = true,
  })
  vim.api.nvim_set_option_value("winhl", "Normal:RummyHudText,FloatBorder:RummyHudBorder", { win = hud_win })

  hud_timer = vim.uv.new_timer()
  hud_timer:start(duration_ms, 0, vim.schedule_wrap(function()
    close_hud()
  end))
end

-- Virtual text on line 1 of a buffer
M.set_virtual_text = function(bufnr, text)
  vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)
  if text and text ~= "" then
    vim.api.nvim_buf_set_extmark(bufnr, ns_id, 0, 0, {
      virt_text = {{ text, "RummyVirtualText" }},
      virt_text_pos = "eol",
    })
  end
end

M.clear_virtual_text = function(bufnr)
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)
  end
end

-- Clear virtual text on all project buffers
M.clear_all_virtual_text = function()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      vim.api.nvim_buf_clear_namespace(buf, ns_id, 0, -1)
    end
  end
end

return M
