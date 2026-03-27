local M = {}

local STATUS_TEXT_MAX = 30

local status_icons = {
  thinking = "󰔟",
  processing = "󱎘",
  retrying = "",
  completed = "󰄬",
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
  local client = require("rummy.client")
  local parts = {}

  -- Persona:Alias+Skills
  local persona = client.get_persona_name()
  local alias = client.get_model_display()
  local skills = client.get_active_skill_count()

  if not client.has_interacted() and not client.get_current_run_id() then
    return ""
  end

  local identity = ""
  if persona then identity = persona .. ":" end
  identity = identity .. alias
  if skills > 0 then identity = identity .. "+" .. skills end
  table.insert(parts, identity)

  -- Only show run details if there's an active run
  if not client.get_current_run_id() then
    return table.concat(parts, " ")
  end

  -- [Turn] Icon StatusText
  local turn = client.get_run_turn()
  local status = client.get_run_status()
  local status_text = client.get_run_status_text()

  if turn then
    local icon = status_icons[status] or ""
    local turn_part = "[" .. tostring(turn) .. "] " .. icon
    if status_text then
      local truncated = status_text
      if #truncated > STATUS_TEXT_MAX then
        truncated = truncated:sub(1, STATUS_TEXT_MAX - 1) .. "…"
      end
      turn_part = turn_part .. " " .. truncated
    end
    table.insert(parts, turn_part)
  end

  -- Tokens
  local tokens_in, tokens_out = client.get_run_tokens()
  if tokens_in > 0 or tokens_out > 0 then
    table.insert(parts, "↓" .. format_tokens(tokens_in) .. " ↑" .. format_tokens(tokens_out))
  end

  -- Cost
  local cost = client.get_run_cost()
  if cost then
    table.insert(parts, "$" .. string.format("%.4f", cost))
  end

  -- Temperature (only when non-default)
  local temp = client.get_temperature()
  if temp then
    table.insert(parts, "°" .. string.format("%.1f", temp))
  end

  -- Yolo
  if require("rummy.diff").is_yolo() then
    table.insert(parts, "󰈻")
  end

  return table.concat(parts, "  ")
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
