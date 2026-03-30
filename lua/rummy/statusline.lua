local M = {}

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

  -- Persona:Alias
  local persona = client.get_persona_name()
  local alias = client.get_model_display()

  if not client.has_interacted() and not client.get_current_run() then
    return ""
  end

  local identity = ""
  if persona then identity = persona .. ":" end
  identity = identity .. alias
  table.insert(parts, identity)

  -- Only show run details if there's an active run
  if not client.get_current_run() then
    return table.concat(parts, "  ")
  end

  -- [Turn] Icon
  local turn = client.get_run_turn()
  local status = client.get_run_status()
  if turn then
    table.insert(parts, "[" .. tostring(turn) .. "]" .. (status_icons[status] or ""))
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

  -- Context bar
  local ctx_max = client.get_context_max()
  if ctx_max and ctx_max > 0 then
    local ctx_eff = client.get_context_effective() or ctx_max
    local bar_width = 10
    local used_frac = math.min(tokens_in / ctx_max, 1)
    local limit_frac = math.min(ctx_eff / ctx_max, 1)
    local used_cells = math.floor(used_frac * bar_width + 0.5)
    local limit_cell = math.floor(limit_frac * bar_width + 0.5)

    local bar = {}
    for i = 1, bar_width do
      if i == limit_cell and limit_cell < bar_width then
        table.insert(bar, "│")
      elseif i <= used_cells then
        table.insert(bar, "█")
      else
        table.insert(bar, "░")
      end
    end
    table.insert(parts, "[" .. table.concat(bar) .. "]")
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
