local M = {}

local status_icons = {
  thinking = "◌",
  processing = "◉",
  retrying = "↻",
  disconnected = "✗",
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

local visibility_labels = {
  active = "Active",
  read_only = "ReadOnly",
  ignored = "Ignored",
  mappable = "Mappable",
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

M.file_hl = function()
  local vis = require("rummy.hud").get_buffer_visibility()
  return visibility_hls[vis] or "RummyStatus_Default"
end

M.file_visibility = function()
  local vis = require("rummy.hud").get_buffer_visibility()
  return visibility_labels[vis]
end

M.text = function()
  local state = require("rummy.state")
  local parts = {}

  -- File visibility — always shown when known
  local vis = M.file_visibility()
  if vis then table.insert(parts, vis) end

  local run = require("rummy.run_tab").current_alias() or vim.b.rummy_run
  if not run then
    local name = vim.api.nvim_buf_get_name(0)
    run = name:match("^rummy://input/(.+)$")
  end
  if not run then
    return table.concat(parts, "  ")
  end

  local persona = state.get_persona_name()
  local alias = state.get_model_display(run)
  local identity = "⚡"
  if persona then identity = identity .. persona .. ":" end
  identity = identity .. alias
  table.insert(parts, identity)

  local turn = state.get_run_turn(run)
  local status = state.get_run_status(run)
  table.insert(parts, "[" .. tostring(turn or 0) .. "]" .. (status_icons[status] or ""))

  local tokens_in, tokens_out = state.get_run_tokens(run)
  table.insert(parts, "↑" .. format_tokens(tokens_in) .. " ↓" .. format_tokens(tokens_out))

  local cost = state.get_run_cost(run)
  table.insert(parts, "$" .. string.format("%.4f", cost or 0))

  -- Show the same numbers the model sees on the <prompt> tag: tokensFree
  -- out of the hard ceiling. Matches the 413 trigger and the model's
  -- budget arithmetic.
  local ceiling = state.get_budget_ceiling(run)
  local free = state.get_budget_free(run)
  if ceiling and ceiling > 0 and free ~= nil then
    local used = ceiling - free
    local pct = math.floor(used / ceiling * 100 + 0.5)
    table.insert(parts, "⊞[" .. pct .. "% of " .. format_tokens(ceiling) .. "]")
  else
    table.insert(parts, "⊞[0%]")
  end

  if require("rummy.diff").is_yolo() then
    table.insert(parts, "󰈻")
  end

  return table.concat(parts, "  ")
end

M.native = function()
  local content = M.text()
  if content == "" then return "" end
  local hl = M.file_hl()
  return "%#" .. hl .. "# " .. content:gsub("%%", "%%%%") .. " %*"
end

M.expr = function()
  return "%{%v:lua.require('rummy.statusline').native()%}"
end

return M
