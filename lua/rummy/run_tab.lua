-- Run tab management. Each run gets its own tab with a waterfall log.

local M = {}
local state = require("rummy.state")

local tabs = {} -- alias → tab_state

-- tab_state shape:
-- {
--   tabpage, waterfall_buf, waterfall_win,
--   rendered_keys = {},   -- set of entry ids already rendered
--   model = string|nil,
--   current_turn = nil,   -- turn number of the currently open <turn> element
-- }

-- Hidden: don't show (internal plumbing or data, not logging)
local hidden = {
  user = true, assistant = true, instructions = true, progress = true,
  known = true, unknown = true,
}

-- Noisy attributes to exclude
local attr_blacklist = { merge = true, patch = true, action = true }

-- Schemes whose body is rendered inline. Everything else collapses to
-- a self-closing one-liner so the waterfall stays scannable.
local body_tags = { prompt = true, update = true, ["error"] = true }

-- ── Fold expression ─────────────────────────────────────────────────

-- Tags that stay expanded (not folded). Mirrors body_tags.
local open_tags = { prompt = true, update = true, ["error"] = true }

function _G.RummyWaterfallFold(lnum)
  local line = vim.fn.getline(lnum)
  -- Multi-line open tag: check if it's an open_tag
  local tag = line:match("^%s*<(%w+)[%s>]")
  if tag then
    if open_tags[tag] then return "0" end
    -- Closing tags
    if line:match("^%s*</") then return "0" end
    -- Self-closing
    if line:match("/>%s*$") then return "1" end
    -- Opening a foldable element
    return ">1"
  end
  -- Lines inside a multi-line element
  local prev = vim.fn.getline(lnum - 1)
  if prev:match("^%s*<(%w+)[%s>]") and not prev:match("/>%s*$") then
    local ptag = prev:match("^%s*<(%w+)")
    if ptag and open_tags[ptag] then return "0" end
  end
  return "="
end

-- ── Entry formatting ────────────────────────────────────────────────

local function escape_xml(s)
  return s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
end

local function parse_attributes(raw)
  if not raw or raw == "" then return nil end
  if type(raw) == "table" then return raw end
  local ok, parsed = pcall(vim.json.decode, raw)
  if ok and type(parsed) == "table" then return parsed end
  return nil
end

local function format_entry(entry)
  local parsed = parse_attributes(entry.attributes) or {}
  -- Log entries carry attributes.action as the tag name; everything else
  -- identifies via its path scheme. Bare file paths → "file".
  local scheme
  if entry.path and entry.path:sub(1, 6) == "log://" then
    -- attributes.action is authoritative; fall back to parsing the path: log://turn_N/ACTION/slug
    scheme = parsed.action or entry.path:match("^log://[^/]+/([^/]+)")
  elseif entry.path and entry.path:match("://") then
    scheme = entry.path:match("^(.-)://")
  else
    scheme = "file"
  end
  if hidden[scheme] then return nil end

  local body = entry.body or ""
  local status = entry.status

  -- Build XML attribute string from all entry attributes
  local attrs = ""
  if status and status ~= 200 and status ~= "info" then
    attrs = attrs .. " status=\"" .. tostring(status) .. "\""
  end
  if parsed then
    for key, val in pairs(parsed) do
      if not attr_blacklist[key] then
        if type(val) == "string" and val ~= "" then
          local safe = escape_xml(val:gsub("\n", " "):sub(1, 120))
          attrs = attrs .. " " .. key .. "=\"" .. safe .. "\""
        elseif type(val) == "number" then
          attrs = attrs .. " " .. key .. "=\"" .. tostring(val) .. "\""
        elseif type(val) == "boolean" then
          attrs = attrs .. " " .. key .. "=\"" .. tostring(val) .. "\""
        end
      end
    end
  end

  if not body_tags[scheme] or body == "" then
    return { "      <" .. scheme .. attrs .. "/>" }
  end

  if body:find("\n") then
    local lines = { "      <" .. scheme .. attrs .. ">" }
    for _, line in ipairs(vim.split(body, "\n")) do
      table.insert(lines, "        " .. line)
    end
    table.insert(lines, "      </" .. scheme .. ">")
    return lines
  end

  return { "      <" .. scheme .. attrs .. ">" .. escape_xml(body) .. "</" .. scheme .. ">" }
end

-- ── Scroll management ───────────────────────────────────────────────

local function should_auto_scroll(tab)
  if not vim.api.nvim_tabpage_is_valid(tab.tabpage) then return true end
  local cur_win = vim.api.nvim_get_current_win()
  local cur_buf = vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_buf(cur_win)
  -- Don't scroll if the user is reading the waterfall
  return cur_buf ~= tab.waterfall_buf
end

local function scroll_to_bottom(tab)
  if not vim.api.nvim_tabpage_is_valid(tab.tabpage) then return end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab.tabpage)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == tab.waterfall_buf then
      local total = vim.api.nvim_buf_line_count(tab.waterfall_buf)
      pcall(vim.api.nvim_win_set_cursor, win, { total, 0 })
    end
  end
end

-- ── Run tag with telemetry ──────────────────────────────────────────

local function build_run_tag(alias)
  local attrs = "name=\"" .. alias .. "\""
  local model = state.get_run_model(alias)
  if model then attrs = attrs .. " model=\"" .. model .. "\"" end
  local tokens_in, tokens_out = state.get_run_tokens(alias)
  if tokens_in > 0 then attrs = attrs .. " tokens_in=\"" .. tokens_in .. "\"" end
  if tokens_out > 0 then attrs = attrs .. " tokens_out=\"" .. tokens_out .. "\"" end
  local cost = state.get_run_cost(alias)
  if cost and cost > 0 then attrs = attrs .. " cost=\"" .. string.format("%.6f", cost) .. "\"" end
  return "<run " .. attrs .. ">"
end

local function refresh_run_tag(tab, alias)
  if not vim.api.nvim_buf_is_valid(tab.waterfall_buf) then return end
  vim.api.nvim_set_option_value("modifiable", true, { buf = tab.waterfall_buf })
  vim.api.nvim_buf_set_lines(tab.waterfall_buf, 0, 1, false, { build_run_tag(alias) })
  vim.api.nvim_set_option_value("modifiable", false, { buf = tab.waterfall_buf })
end

-- ── Tab lifecycle ───────────────────────────────────────────────────

M.open = function(alias, model)
  if not alias then return end

  local existing = tabs[alias]
  if existing and vim.api.nvim_tabpage_is_valid(existing.tabpage) then
    vim.api.nvim_set_current_tabpage(existing.tabpage)
    -- Focus input buffer if it exists
    if existing.input_buf then
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(existing.tabpage)) do
        if vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_buf(w) == existing.input_buf then
          vim.api.nvim_set_current_win(w)
          break
        end
      end
    end
    return
  end

  vim.cmd("tabnew")
  local tabpage = vim.api.nvim_get_current_tabpage()
  local win = vim.api.nvim_get_current_win()

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.g.xml_syntax_folding = 1
  vim.api.nvim_set_option_value("filetype", "xml", { buf = buf })
  vim.api.nvim_buf_set_name(buf, "rummy://run/" .. alias)

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { build_run_tag(alias) })
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  vim.api.nvim_win_set_buf(win, buf)

  vim.api.nvim_set_option_value("wrap", true, { win = win })
  vim.api.nvim_set_option_value("scrolloff", 3, { win = win })
  vim.api.nvim_set_option_value("foldmethod", "expr", { win = win })
  vim.api.nvim_set_option_value("foldexpr", "v:lua.RummyWaterfallFold(v:lnum)", { win = win })
  vim.api.nvim_set_option_value("foldenable", true, { win = win })
  vim.api.nvim_set_option_value("foldlevel", 0, { win = win })
  vim.api.nvim_set_option_value("number", false, { win = win })
  vim.api.nvim_set_option_value("relativenumber", false, { win = win })
  vim.api.nvim_set_option_value("signcolumn", "no", { win = win })
  vim.api.nvim_set_option_value("cursorline", false, { win = win })
  vim.api.nvim_set_option_value("statusline", " ", { win = win })
  vim.api.nvim_set_option_value("winbar", " ⚡" .. alias .. " ", { win = win })

  -- Scroll waterfall to bottom
  local total = vim.api.nvim_buf_line_count(buf)
  pcall(vim.api.nvim_win_set_cursor, win, { total, 0 })

  -- Create input split at the bottom (takes focus)
  local input_buf = require("rummy.input").create(alias, model)

  tabs[alias] = {
    tabpage = tabpage,
    waterfall_buf = buf,
    waterfall_win = win,
    input_buf = input_buf,
    rendered_keys = {},
    model = model,
    current_turn = nil,
  }

  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      for a, t in pairs(tabs) do
        if t.waterfall_buf == buf then
          tabs[a] = nil
          break
        end
      end
    end,
  })
end

M.close = function(alias)
  local tab = tabs[alias]
  if not tab then return end
  if vim.api.nvim_tabpage_is_valid(tab.tabpage) then
    pcall(vim.cmd, "tabclose " .. vim.api.nvim_tabpage_get_number(tab.tabpage))
  end
  if vim.api.nvim_buf_is_valid(tab.waterfall_buf) then
    vim.api.nvim_buf_delete(tab.waterfall_buf, { force = true })
  end
  if tab.input_buf and vim.api.nvim_buf_is_valid(tab.input_buf) then
    vim.api.nvim_buf_delete(tab.input_buf, { force = true })
  end
  tabs[alias] = nil
end

M.close_all = function()
  for alias in pairs(tabs) do M.close(alias) end
end

M.focus = function(alias)
  local tab = tabs[alias]
  if tab and vim.api.nvim_tabpage_is_valid(tab.tabpage) then
    vim.api.nvim_set_current_tabpage(tab.tabpage)
    return true
  end
  return false
end

M.has_tab = function(alias)
  local tab = tabs[alias]
  return tab ~= nil and vim.api.nvim_tabpage_is_valid(tab.tabpage)
end

M.get_waterfall_win = function(alias)
  local tab = tabs[alias]
  if not tab then return nil end
  -- Find the window showing the waterfall buffer
  if not vim.api.nvim_tabpage_is_valid(tab.tabpage) then return nil end
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(tab.tabpage)) do
    if vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_buf(w) == tab.waterfall_buf then
      return w
    end
  end
  return nil
end

M.get_waterfall_buf = function(alias)
  local tab = tabs[alias]
  if tab then return tab.waterfall_buf end
  return nil
end

M.current_alias = function()
  local current_tab = vim.api.nvim_get_current_tabpage()
  for alias, tab in pairs(tabs) do
    if tab.tabpage == current_tab then return alias end
  end
  return nil
end

-- ── Waterfall rendering ─────────────────────────────────────────────

M.append_history = function(alias, history)
  if not alias then return end
  if not M.has_tab(alias) then M.open(alias) end

  local tab = tabs[alias]
  if not tab or not vim.api.nvim_buf_is_valid(tab.waterfall_buf) then return end

  -- Dedupe by entry id (insertion-order stable; path is not unique
  -- across forks or re-fetches that include resolved counterparts).
  local new_lines = {}
  for _, entry in ipairs(history or {}) do
    local key = entry.id or entry.path
    if type(entry) == "table" and key and not tab.rendered_keys[key] then
      tab.rendered_keys[key] = true

      local entry_turn = entry.turn
      if entry_turn and entry_turn ~= tab.current_turn then
        if tab.current_turn then table.insert(new_lines, "    </turn>") end
        table.insert(new_lines, "    <turn n=\"" .. tostring(entry_turn) .. "\">")
        tab.current_turn = entry_turn
      end

      local lines = format_entry(entry)
      if lines then vim.list_extend(new_lines, lines) end
    end
  end

  -- Update run tag with latest telemetry
  refresh_run_tag(tab, alias)

  if #new_lines == 0 then return end

  local should_scroll = should_auto_scroll(tab)

  vim.api.nvim_set_option_value("modifiable", true, { buf = tab.waterfall_buf })
  vim.api.nvim_buf_set_lines(tab.waterfall_buf, -1, -1, false, new_lines)
  vim.api.nvim_set_option_value("modifiable", false, { buf = tab.waterfall_buf })

  if should_scroll then scroll_to_bottom(tab) end
end

M.close_document = function(alias)
  local tab = tabs[alias]
  if not tab or not vim.api.nvim_buf_is_valid(tab.waterfall_buf) then return end
  if tab.closed then return end

  local closing = {}
  if tab.current_turn then table.insert(closing, "    </turn>") end
  table.insert(closing, "</run>")
  tab.closed = true

  vim.api.nvim_set_option_value("modifiable", true, { buf = tab.waterfall_buf })
  vim.api.nvim_buf_set_lines(tab.waterfall_buf, -1, -1, false, closing)
  vim.api.nvim_set_option_value("modifiable", false, { buf = tab.waterfall_buf })

  refresh_run_tag(tab, alias)
end

M.update_status = function(alias)
  local tab = tabs[alias]
  if not tab or not vim.api.nvim_tabpage_is_valid(tab.tabpage) then return end

  local icon = state.run_glyph(alias)
  local turn = state.get_run_turn(alias)
  local turn_str = turn and ("[" .. tostring(turn) .. "]") or ""
  local model = tab.model or state.get_run_model(alias) or ""
  local cost = state.get_run_cost(alias)
  local cost_str = cost and cost > 0 and ("$" .. string.format("%.4f", cost)) or ""
  local winbar = " ⚡" .. alias .. " " .. model .. " " .. turn_str .. icon
  if cost_str ~= "" then winbar = winbar .. " " .. cost_str end
  winbar = winbar .. " "

  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab.tabpage)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == tab.waterfall_buf then
      pcall(vim.api.nvim_set_option_value, "winbar", winbar, { win = win })
    end
  end
end

M.rename = function(old_alias, new_alias)
  local tab = tabs[old_alias]
  if not tab then return end

  tabs[new_alias] = tab
  tabs[old_alias] = nil

  if vim.api.nvim_buf_is_valid(tab.waterfall_buf) then
    pcall(vim.api.nvim_buf_set_name, tab.waterfall_buf, "rummy://run/" .. new_alias)
    vim.api.nvim_set_option_value("modifiable", true, { buf = tab.waterfall_buf })
    vim.api.nvim_buf_set_lines(tab.waterfall_buf, 0, 1, false, { build_run_tag(new_alias) })
    vim.api.nvim_set_option_value("modifiable", false, { buf = tab.waterfall_buf })
  end

  M.update_status(new_alias)
end

-- ── Setup ───────────────────────────────────────────────────────────

M.setup = function()
  M.close_all()
end

return M
