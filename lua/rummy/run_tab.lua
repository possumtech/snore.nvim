-- Run tab management. Each run gets its own tab with a waterfall log.

local M = {}

local tabs = {} -- alias → { tabpage, waterfall_buf, waterfall_win, rendered_paths, model }

-- Expanded: show full body
local expanded = { prompt = true, summarize = true, update = true, error = true }

-- Hidden: don't show at all
local hidden = { user = true, assistant = true, instructions = true, progress = true }

-- ── Entry formatting ────────────────────────────────────────────────

local function escape_xml(s)
  return s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
end

local function format_entry(entry)
  local scheme = entry.scheme or entry.tool or (entry.path and entry.path:match("^(.-)://")) or "?"
  if hidden[scheme] then return nil end

  local body = entry.body or ""
  local turn = entry.turn
  local status = entry.status

  -- Build attribute string
  local attrs = ""
  if turn and turn ~= "" then attrs = attrs .. " turn=\"" .. tostring(turn) .. "\"" end
  if status and status ~= 200 and status ~= "info" then
    attrs = attrs .. " status=\"" .. tostring(status) .. "\""
  end

  if expanded[scheme] and body ~= "" then
    local lines = { "<" .. scheme .. attrs .. ">" }
    for _, line in ipairs(vim.split(body, "\n")) do
      table.insert(lines, line)
    end
    table.insert(lines, "</" .. scheme .. ">")
    return lines
  end

  -- One-liner
  if body ~= "" then
    local preview = escape_xml(body:gsub("\n", " "):sub(1, 80))
    return { "<" .. scheme .. attrs .. ">" .. preview .. "</" .. scheme .. ">" }
  end
  return { "<" .. scheme .. attrs .. "/>" }
end

-- ── Scroll management ───────────────────────────────────────────────

local function is_at_bottom(tab)
  if not vim.api.nvim_tabpage_is_valid(tab.tabpage) then return true end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab.tabpage)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == tab.waterfall_buf then
      local top = vim.fn.line("w0", win)
      local height = vim.api.nvim_win_get_height(win)
      local total = vim.api.nvim_buf_line_count(tab.waterfall_buf)
      if (top + height - 1) >= (total - 3) then return true end
    end
  end
  return false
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

-- ── Tab lifecycle ───────────────────────────────────────────────────

M.open = function(alias, model)
  if not alias then return end

  -- If tab exists and is valid, switch to it
  local existing = tabs[alias]
  if existing and vim.api.nvim_tabpage_is_valid(existing.tabpage) then
    vim.api.nvim_set_current_tabpage(existing.tabpage)
    return
  end

  -- Create new tab
  vim.cmd("tabnew")
  local tabpage = vim.api.nvim_get_current_tabpage()
  local win = vim.api.nvim_get_current_win()

  -- Create waterfall buffer
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_set_option_value("filetype", "xml", { buf = buf })
  vim.api.nvim_buf_set_name(buf, "rummy://run/" .. alias)

  -- Write the opening tag
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "<run name=\"" .. alias .. "\">" })
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  vim.api.nvim_win_set_buf(win, buf)

  -- Window options
  vim.api.nvim_set_option_value("wrap", true, { win = win })
  vim.api.nvim_set_option_value("scrolloff", 3, { win = win })
  vim.api.nvim_set_option_value("winbar", " ⚡" .. alias .. " ", { win = win })

  -- Store state
  tabs[alias] = {
    tabpage = tabpage,
    waterfall_buf = buf,
    waterfall_win = win,
    rendered_paths = {},
    model = model,
  }

  -- Clean up on buffer wipe (user closes tab externally)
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
  tabs[alias] = nil
end

M.close_all = function()
  for alias, _ in pairs(tabs) do
    M.close(alias)
  end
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

M.current_alias = function()
  local current_tab = vim.api.nvim_get_current_tabpage()
  for alias, tab in pairs(tabs) do
    if tab.tabpage == current_tab then return alias end
  end
  return nil
end

-- ── Waterfall rendering ─────────────────────────────────────────────

M.append_history = function(alias, history, summary)
  if not alias then return end

  -- Lazy-create tab if notification arrives before startRun callback
  if not M.has_tab(alias) then
    M.open(alias)
  end

  local tab = tabs[alias]
  if not tab or not vim.api.nvim_buf_is_valid(tab.waterfall_buf) then return end

  local new_lines = {}
  for _, entry in ipairs(history or {}) do
    if type(entry) == "table" and entry.path and not tab.rendered_paths[entry.path] then
      tab.rendered_paths[entry.path] = true
      local lines = format_entry(entry)
      if lines then vim.list_extend(new_lines, lines) end
    end
  end

  if #new_lines == 0 then return end

  local should_scroll = is_at_bottom(tab)

  vim.api.nvim_set_option_value("modifiable", true, { buf = tab.waterfall_buf })
  vim.api.nvim_buf_set_lines(tab.waterfall_buf, -1, -1, false, new_lines)
  vim.api.nvim_set_option_value("modifiable", false, { buf = tab.waterfall_buf })

  if should_scroll then
    scroll_to_bottom(tab)
  end
end

M.update_status = function(alias, status, turn)
  local tab = tabs[alias]
  if not tab then return end
  if not vim.api.nvim_tabpage_is_valid(tab.tabpage) then return end

  local icon = ({
    thinking = "◌", processing = "◉", retrying = "↻",
    [100] = "◌", [102] = "◉", [200] = "✓", [202] = "⏳", [499] = "✗", [500] = "✗",
  })[status] or ""
  local turn_str = turn and ("[" .. tostring(turn) .. "]") or ""
  local winbar = " ⚡" .. alias .. " " .. turn_str .. icon .. " "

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
    -- Update the opening tag
    vim.api.nvim_set_option_value("modifiable", true, { buf = tab.waterfall_buf })
    vim.api.nvim_buf_set_lines(tab.waterfall_buf, 0, 1, false, { "<run name=\"" .. new_alias .. "\">" })
    vim.api.nvim_set_option_value("modifiable", false, { buf = tab.waterfall_buf })
  end

  M.update_status(new_alias, nil, nil)
end

-- ── Setup ───────────────────────────────────────────────────────────

M.setup = function()
  -- Cleanup all tabs on plugin re-setup
  M.close_all()
end

return M
