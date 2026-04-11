local M = {}

local status_icons = {
  -- Progress statuses (from run/progress events)
  thinking = "◌",
  processing = "◉",
  retrying = "↻",
  disconnected = "✗",
  -- HTTP status codes (from run status)
  [100] = "◌",  -- queued
  [102] = "◉",  -- running
  [200] = "✓",  -- completed
  [202] = "⏳", -- proposed
  [499] = "✗",  -- aborted
  [500] = "✗",  -- failed
}

local visibility_hls = {
  active = "RummyStatus_Active",
  read_only = "RummyStatus_ReadOnly",
  mappable = "RummyStatus_Mappable",
  ignored = "RummyStatus_Ignored",
}

local function format_tokens(n)
  if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
  if n >= 1000 then return string.format("%.1fk", n / 1000) end
  return tostring(n)
end

local cached_text = ""
local dirty = true

M.mark_dirty = function() dirty = true end

M.setup_highlights = function()
  local hl = function(name, opts)
    opts.default = true
    vim.api.nvim_set_hl(0, name, opts)
  end
  hl("RummyStatus_Active", { fg = "#88cc88", bg = "#1a2e1a", bold = true })
  hl("RummyStatus_ReadOnly", { fg = "#88aacc", bg = "#1a1a2e", bold = true })
  hl("RummyStatus_Mappable", { fg = "#aaaaaa", bg = "#1a1a1a" })
  hl("RummyStatus_Ignored", { fg = "#cc8888", bg = "#2e1a1a" })
  hl("RummyStatus_Default", { fg = "#888888", bg = "#1a1a1a" })
  hl("RummyStatus_Yolo", { fg = "#ffaa00", bold = true })
end

-- Returns the highlight group name for the current buffer's file visibility.
M.file_hl = function()
  local vis = require("rummy.hud").get_buffer_visibility()
  return visibility_hls[vis] or "RummyStatus_Default"
end

-- Returns a plain string for statusline rendering (no %# highlights).
-- Statusline plugins (lualine, etc.) call this and apply their own highlighting.
M.text = function()
  if not dirty then return cached_text end
  dirty = false

  local client = require("rummy.client")
  local parts = {}

  -- Persona:Alias
  local persona = client.get_persona_name()
  local alias = client.get_model_display()

  if not client.get_current_run() then
    return ""
  end

  local identity = "⚡"
  if persona then identity = identity .. persona .. ":" end
  identity = identity .. alias
  table.insert(parts, identity)

  -- [Turn] Icon
  local turn = client.get_run_turn()
  local status = client.get_run_status()
  table.insert(parts, "[" .. tostring(turn or 0) .. "]" .. (status_icons[status] or ""))

  -- Tokens
  local tokens_in, tokens_out = client.get_run_tokens()
  table.insert(parts, "↓" .. format_tokens(tokens_in) .. " ↑" .. format_tokens(tokens_out))

  -- Cost
  local cost = client.get_run_cost()
  table.insert(parts, "$" .. string.format("%.4f", cost or 0))

  -- Context usage (per-turn tokens vs context window)
  local ctx_max = client.get_context_max()
  local ctx_eff = client.get_context_effective() or ctx_max
  local ctx_used = client.get_turn_tokens() or 0
  if ctx_eff and ctx_eff > 0 then
    local pct = math.floor(ctx_used / ctx_eff * 100 + 0.5)
    table.insert(parts, "⊞[" .. pct .. "% of " .. format_tokens(ctx_eff) .. "]")
  else
    table.insert(parts, "⊞[0%]")
  end

  -- Yolo
  if require("rummy.diff").is_yolo() then
    table.insert(parts, "󰈻")
  end

  cached_text = table.concat(parts, "  ")
  return cached_text
end

-- For native statusline: returns text wrapped in file-visibility highlight
M.native = function()
  local content = M.text()
  if content == "" then return "" end
  local hl = M.file_hl()
  return "%#" .. hl .. "# " .. content:gsub("%%", "%%%%") .. " %*"
end

-- For native statusline usage: returns a %{} expression string
M.expr = function()
  return "%{%v:lua.require('rummy.statusline').native()%}"
end

return M
