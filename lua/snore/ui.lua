local M = {}
local client = require("snore.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("snore_ui")

-- Custom fold text: +------- TITLE -------+
function _G.SnoreFoldText()
  local line = vim.fn.getline(vim.v.foldstart)
  local width = vim.api.nvim_win_get_width(0)
  if width == 0 then width = 80 end
  
  -- Extract title from ╭─── TITLE ───╮ or similar
  local title = line:match("─%s*(.-)%s*─") or "Folded"
  
  local prefix = "+-"
  local suffix = "-+"
  local fill_len = width - #prefix - #suffix - #title - 2
  if fill_len < 0 then fill_len = 0 end
  
  return prefix .. string.rep("-", math.floor(fill_len/2)) .. " " .. title .. " " .. string.rep("-", math.ceil(fill_len/2)) .. suffix
end

local function setup_highlights()
  -- Bold primary colors: White text on Primary backgrounds
  vim.api.nvim_set_hl(0, "SnoreBoxHeader", { fg = "#FFFFFF", bg = "#0000FF", bold = true })
  vim.api.nvim_set_hl(0, "SnoreBoxRequest", { fg = "#FFFFFF", bg = "#008000", bold = true })
  vim.api.nvim_set_hl(0, "SnoreBoxReasoning", { fg = "#FFFFFF", bg = "#FF4500", bold = true })
  vim.api.nvim_set_hl(0, "SnoreBoxContent", { fg = "#FFFFFF", bg = "#800080", bold = true })
  vim.api.nvim_set_hl(0, "SnoreBoxUsage", { fg = "#FFFFFF", bg = "#FF0000", bold = true })
  vim.api.nvim_set_hl(0, "SnoreTurnBox", { fg = "#FFFFFF", bg = "#333333", bold = true })
end

local function ensure_buffer()
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_option(bufnr, "buftype", "nofile")
    vim.api.nvim_buf_set_option(bufnr, "swapfile", false)
    vim.api.nvim_buf_set_option(bufnr, "filetype", "markdown")
    vim.api.nvim_buf_set_name(bufnr, "SNORE History")
    vim.api.nvim_buf_set_option(bufnr, "modifiable", false)
    setup_highlights()
  end
  return bufnr
end

local function draw_box(buf, title, content, hl_group, should_collapse, width)
  vim.api.nvim_buf_set_option(buf, "modifiable", true)
  
  local title_text = " " .. title .. " "
  local total_dashes = width - 2 - #title_text
  local left_dashes = math.floor(total_dashes / 2)
  local right_dashes = total_dashes - left_dashes
  
  local top_border = "╭" .. string.rep("─", left_dashes) .. title_text .. string.rep("─", right_dashes) .. "╮"
  local bottom_border = "╰" .. string.rep("─", width - 2) .. "╯"

  local start_line = vim.api.nvim_buf_line_count(buf)
  if start_line == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
    start_line = 0
  end

  local lines = { "│ " .. top_border .. " │" }
  local content_lines = vim.split(tostring(content or ""), "\n")
  for _, line in ipairs(content_lines) do
    local max_w = width - 4
    local rem = line
    if rem == "" then
      table.insert(lines, "│ │ " .. string.rep(" ", max_w) .. " │ │")
    else
      while #rem > 0 do
        local chunk = rem:sub(1, max_w)
        rem = rem:sub(max_w + 1)
        local pad = string.rep(" ", max_w - #chunk)
        table.insert(lines, "│ │ " .. chunk .. pad .. " │ │")
      end
    end
  end
  table.insert(lines, "│ " .. bottom_border .. " │")


  vim.api.nvim_buf_set_lines(buf, start_line == 0 and 0 or -1, -1, false, lines)
  local box_end_line = vim.api.nvim_buf_line_count(buf) - 1
  
  for i = start_line, box_end_line do
    vim.api.nvim_buf_add_highlight(buf, ns_id, hl_group, i, 0, -1)
  end

  if box_end_line > start_line + 1 then
    vim.api.nvim_buf_call(buf, function()
      vim.cmd(string.format("%d,%dfold", start_line + 1, box_end_line + 1))
      if should_collapse then
        vim.cmd(string.format("%dfoldclose", start_line + 1))
      else
        vim.cmd(string.format("%dfoldopen", start_line + 1))
      end
    end)
  end
  vim.api.nvim_buf_set_option(buf, "modifiable", false)
end

local function format_json(str)
  if not str or str == "" or str == "{}" then return "" end
  local ok, data = pcall(vim.json.decode, str)
  if not ok then return str end
  
  local inspected = vim.inspect(data)
  if type(data) == "table" then
    -- Remove the outermost level of {} brackets from vim.inspect output
    local lines = vim.split(inspected, "\n")
    if #lines >= 2 and lines[1]:match("^%s*{%s*$") and lines[#lines]:match("^%s*}%s*$") then
      table.remove(lines, #lines)
      table.remove(lines, 1)
      -- Optional: unindent all lines
      for i, line in ipairs(lines) do
        lines[i] = line:gsub("^  ", "")
      end
      inspected = table.concat(lines, "\n")
    elseif #lines == 1 and lines[1]:match("^{.*}$") then
      inspected = lines[1]:match("^{(.*)}$")
    end
  end
  return vim.trim(inspected)
end

M.render_turn = function(turn)
  local buf = ensure_buffer()
  
  -- Collapse previous turns
  vim.api.nvim_buf_set_option(buf, "modifiable", true)
  vim.api.nvim_buf_call(buf, function()
    vim.cmd("silent! %foldclose")
  end)

  local win_w = vim.api.nvim_win_get_width(win_id or 0)
  if win_w <= 0 then win_w = 80 end
  
  local start_of_turn = vim.api.nvim_buf_line_count(buf)
  if start_of_turn == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
    start_of_turn = 0
  end

  -- Outer TURN Box
  local turn_title = " Turn ID: " .. tostring(turn.id or "unknown") .. " "
  local dashes = win_w - 2 - #turn_title
  local top = "╭" .. string.rep("─", math.floor(dashes/2)) .. turn_title .. string.rep("─", math.ceil(dashes/2)) .. "╮"
  local bottom = "╰" .. string.rep("─", win_w - 2) .. "╯"
  
  vim.api.nvim_buf_set_lines(buf, start_of_turn == 0 and 0 or -1, -1, false, { top })
  local turn_start_line = vim.api.nvim_buf_line_count(buf) - 1
  
  local iw = win_w - 4
  draw_box(buf, "HEADERS", format_json(turn.headers), "SnoreBoxHeader", true, iw)
  draw_box(buf, turn.request_method or "ASK", turn.request, "SnoreBoxRequest", false, iw)
  draw_box(buf, "REASONING_CONTENT", format_json(turn.reasoning_content), "SnoreBoxReasoning", turn.is_complete == true, iw)
  draw_box(buf, "CONTENT", turn.content, "SnoreBoxContent", false, iw)
  draw_box(buf, "USAGE", format_json(turn.usage), "SnoreBoxUsage", true, iw)
  
  vim.api.nvim_buf_set_option(buf, "modifiable", true)
  vim.api.nvim_buf_set_lines(buf, -1, -1, false, { bottom, "" })
  local turn_end_line = vim.api.nvim_buf_line_count(buf) - 2
  
  for i = turn_start_line, turn_end_line do
    vim.api.nvim_buf_add_highlight(buf, ns_id, "SnoreTurnBox", i, 0, -1)
  end

  vim.api.nvim_buf_call(buf, function()
    vim.cmd(string.format("%d,%dfold", turn_start_line + 1, turn_end_line + 1))
    vim.cmd(string.format("%dfoldopen", turn_start_line + 1))
  end)

  vim.api.nvim_buf_set_option(buf, "modifiable", false)
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_set_cursor(win_id, { vim.api.nvim_buf_line_count(buf), 0 })
  end
end

M.toggle = function()
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_close(win_id, true)
    win_id = nil
    return
  end

  ensure_buffer()
  local width = math.floor(vim.o.columns * 0.8)
  local height = math.floor(vim.o.lines * 0.8)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  win_id = vim.api.nvim_open_win(bufnr, true, {
    relative = "editor",
    width = width, height = height, row = row, col = col,
    style = "minimal", border = "rounded",
    title = " SNORE ", title_pos = "center",
  })
  
  vim.api.nvim_win_set_option(win_id, "foldmethod", "manual")
  vim.api.nvim_win_set_option(win_id, "foldtext", "v:lua.SnoreFoldText()")
  vim.api.nvim_win_set_option(win_id, "winhighlight", "Normal:Normal,FloatBorder:SnoreTurnBox")
end

M.render = function(text, append)
  local buf = ensure_buffer()
  vim.api.nvim_buf_set_option(buf, "modifiable", true)
  local lines = vim.split(tostring(text or ""), "\n")
  if append then
    vim.api.nvim_buf_set_lines(buf, -1, -1, false, lines)
  else
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  end
  vim.api.nvim_buf_set_option(buf, "modifiable", false)
end

M.ask = function(prompt)
  client.send_async("ask", { prompt = prompt, activeFiles = {} })
  if not (win_id and vim.api.nvim_win_is_valid(win_id)) then M.toggle() end
end

M.act = function(prompt)
  client.send_async("act", { prompt = prompt, activeFiles = {} })
  if not (win_id and vim.api.nvim_win_is_valid(win_id)) then M.toggle() end
end

M.run = function(cmd)
  client.send_async("run", { cmd = cmd })
end

return M
