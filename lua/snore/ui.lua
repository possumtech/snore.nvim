local M = {}
local client = require("snore.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("snore_ui")
local active_run_id = nil
local last_run_line = nil
local last_turn_line = nil

-- High-signal colors
local function setup_highlights()
  vim.api.nvim_set_hl(0, "SnoreRunHeader", { fg = "#FFFFFF", bg = "#222222", bold = true })
  vim.api.nvim_set_hl(0, "SnoreTurnHeader", { fg = "#FFFFFF", bg = "#333333", bold = true })
  vim.api.nvim_set_hl(0, "SnoreSectionHeader", { fg = "#FFFFFF", bg = "#444444" })
  
  -- Section specific colors
  vim.api.nvim_set_hl(0, "SnoreHdr_HEADERS", { fg = "#FFFFFF", bg = "#0000AA", bold = true })
  vim.api.nvim_set_hl(0, "SnoreHdr_ASK", { fg = "#FFFFFF", bg = "#006600", bold = true })
  vim.api.nvim_set_hl(0, "SnoreHdr_CONTENT", { fg = "#FFFFFF", bg = "#660066", bold = true })
  vim.api.nvim_set_hl(0, "SnoreHdr_REASONING", { fg = "#FFFFFF", bg = "#AA4400", bold = true })
  vim.api.nvim_set_hl(0, "SnoreHdr_USAGE", { fg = "#FFFFFF", bg = "#AA0000", bold = true })
end

function _G.SnoreFoldExpr(lnum)
  local line = vim.fn.getline(lnum)
  if line:match("^# ") then return ">1" end
  if line:match("^## ") then return ">2" end
  if line:match("^### ") then return ">3" end
  return "="
end

local function setup_buf(buf)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_set_option_value("filetype", "markdown", { buf = buf })
  vim.api.nvim_buf_set_name(buf, "SNORE History")
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  setup_highlights()
end

local function ensure_buffer()
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    bufnr = vim.api.nvim_create_buf(false, true)
    setup_buf(bufnr)
  end
  return bufnr
end

local function format_json(val)
  if not val or val == "" or val == "{}" or val == "null" then return nil end
  if type(val) == "table" then return vim.inspect(val) end
  local ok, data = pcall(vim.json.decode, val)
  return ok and vim.inspect(data) or val
end

local function append_content(lines, hls)
  local buf = ensure_buffer()
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  local start_line = vim.api.nvim_buf_line_count(buf)
  if start_line == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
    start_line = 0
  end
  
  vim.api.nvim_buf_set_lines(buf, start_line == 0 and 0 or -1, -1, false, lines)
  
  for _, hl in ipairs(hls or {}) do
    vim.api.nvim_buf_set_extmark(buf, ns_id, start_line + hl.line, 0, {
      line_hl_group = hl.group,
      end_line = start_line + hl.line + 1,
    })
  end
  
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  return start_line
end

local function build_turn_lines(turn)
  local lines = { "## Turn: " .. tostring(turn.id or "unknown"), "" }
  local hls = { { group = "SnoreTurnHeader", line = 0 } }
  local section_offsets = {}
  
  local sections = {
    { t = "HEADERS", c = turn.headers, g = "SnoreHdr_HEADERS", wrap = true },
    { t = turn.request_method or "ASK", c = turn.request, g = "SnoreHdr_ASK", wrap = false },
    { t = "REASONING_CONTENT", c = turn.reasoning_content, g = "SnoreHdr_REASONING", wrap = false },
    { t = "CONTENT", c = turn.content, g = "SnoreHdr_CONTENT", wrap = false },
    { t = "USAGE", c = turn.usage, g = "SnoreHdr_USAGE", wrap = true },
  }

  for _, s in ipairs(sections) do
    local content = (s.wrap and format_json(s.c)) or s.c
    if content and content ~= "" then
      section_offsets[s.t] = #lines
      table.insert(hls, { group = s.g, line = #lines })
      table.insert(lines, "### " .. s.t)
      
      if s.wrap then
        table.insert(lines, "```json")
        for _, l in ipairs(vim.split(tostring(content), "\n")) do
          table.insert(lines, l)
        end
        table.insert(lines, "```")
      else
        for _, l in ipairs(vim.split(tostring(content), "\n")) do
          table.insert(lines, l)
        end
      end
      table.insert(lines, "")
    end
  end
  
  return lines, hls, section_offsets
end

local function apply_folding_logic(start_line, section_offsets)
  if not win_id or not vim.api.nvim_win_is_valid(win_id) then return end
  
  vim.api.nvim_win_call(win_id, function()
    -- Level 3 sections (###) start closed by foldlevel=2.
    -- We selectively open ASK/ACT and CONTENT.
    for title, offset in pairs(section_offsets) do
      if title:match("ASK") or title:match("ACT") or title:match("CONTENT") then
        vim.cmd("silent! " .. (start_line + offset + 1) .. "foldopen")
      end
    end
  end)
end

M.render_turn = function(turn)
  local run_id = turn.run_id or ("run-" .. (turn.id or "default"))
  
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    -- Collapse previous turn in this run
    if last_turn_line and run_id == active_run_id then
      vim.api.nvim_win_call(win_id, function()
        vim.cmd("silent! " .. last_turn_line .. "foldclose")
      end)
    end
  end

  if run_id ~= active_run_id then
    if win_id and vim.api.nvim_win_is_valid(win_id) and last_run_line then
      vim.api.nvim_win_call(win_id, function()
        vim.cmd("silent! " .. last_run_line .. "foldclose")
      end)
    end
    active_run_id = run_id
    last_run_line = append_content({ "# Run: " .. (turn.run_title or "Process"), "" }, { { group = "SnoreRunHeader", line = 0 } }) + 1
  end
  
  local lines, hls, offsets = build_turn_lines(turn)
  local s = append_content(lines, hls)
  last_turn_line = s + 1
  
  apply_folding_logic(s, offsets)
  
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_set_cursor(win_id, { vim.api.nvim_buf_line_count(bufnr), 0 })
  end
end

M.render_run = function(run)
  if win_id and vim.api.nvim_win_is_valid(win_id) and last_run_line then
    vim.api.nvim_win_call(win_id, function()
      vim.cmd("silent! " .. last_run_line .. "foldclose")
    end)
  end

  active_run_id = run.id
  local header_lines = { "# Run: " .. tostring(run.title or run.id or "Process"), "" }
  local header_hls = { { group = "SnoreRunHeader", line = 0 } }
  last_run_line = append_content(header_lines, header_hls) + 1
  
  for _, turn in ipairs(run.turns or {}) do
    local lines, hls, offsets = build_turn_lines(turn)
    local s = append_content(lines, hls)
    last_turn_line = s + 1
    apply_folding_logic(s, offsets)
  end
  
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_set_cursor(win_id, { vim.api.nvim_buf_line_count(bufnr), 0 })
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
  win_id = vim.api.nvim_open_win(bufnr, true, {
    relative = "editor",
    width = width, height = height,
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal", border = "rounded",
    title = " SNORE History ", title_pos = "center",
  })
  vim.api.nvim_set_option_value("foldmethod", "expr", { win = win_id })
  vim.api.nvim_set_option_value("foldexpr", "v:lua.SnoreFoldExpr(v:lnum)", { win = win_id })
  vim.api.nvim_set_option_value("foldlevel", 2, { win = win_id }) -- Level 1 (Run) and 2 (Turn) open, Level 3 (Sections) closed.
  vim.api.nvim_set_option_value("conceallevel", 2, { win = win_id })
end

M.render = function(text, append)
  local lines = vim.split(tostring(text or ""), "\n")
  append_content(lines)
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
