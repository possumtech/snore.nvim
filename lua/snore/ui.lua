local M = {}
local client = require("snore.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("snore_ui")
local active_run_id = nil

-- High-signal colors
local function setup_highlights()
  vim.api.nvim_set_hl(0, "SnoreRunHeader", { fg = "#FFFFFF", bg = "#222222", bold = true })
  vim.api.nvim_set_hl(0, "SnoreTurnHeader", { fg = "#FFFFFF", bg = "#333333", bold = true })
  
  -- Section specific block backgrounds (solid)
  vim.api.nvim_set_hl(0, "SnoreBlock_HEADERS", { bg = "#000044" })
  vim.api.nvim_set_hl(0, "SnoreBlock_ASK", { bg = "#002200" })
  vim.api.nvim_set_hl(0, "SnoreBlock_ACT", { bg = "#002200" })
  vim.api.nvim_set_hl(0, "SnoreBlock_CONTENT", { bg = "#220022" })
  vim.api.nvim_set_hl(0, "SnoreBlock_REASONING", { bg = "#331100" })
  vim.api.nvim_set_hl(0, "SnoreBlock_USAGE", { bg = "#330000" })
  vim.api.nvim_set_hl(0, "SnoreBlock_CONTEXT", { bg = "#111111" })
end

function _G.SnoreFoldExpr(lnum)
  local line = vim.fn.getline(lnum)
  if line:match("^# ") then return ">1" end
  if line:match("^## ") then return ">2" end
  if line:match("^### ") then return ">3" end
  if line:match("^#### ") then return ">4" end
  return "="
end

local function setup_buf(buf)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_set_option_value("filetype", "markdown", { buf = buf })
  vim.api.nvim_buf_set_name(buf, "Rummy History")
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

local function is_empty(val)
  if val == nil or val == vim.NIL or val == "" or val == "null" or val == "{}" then return true end
  if type(val) == "table" and next(val) == nil then return true end
  return false
end

local function format_json(val)
  if is_empty(val) then return nil end
  if type(val) == "table" then return vim.inspect(val) end
  local ok, data = pcall(vim.json.decode, val)
  if ok and not is_empty(data) then return vim.inspect(data) end
  return val
end

M.setup = function()
  active_run_id = nil
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
  -- Also find by name just in case bufnr was lost
  local existing = vim.fn.bufnr("Rummy History")
  if existing ~= -1 then
    vim.api.nvim_buf_delete(existing, { force = true })
  end
  bufnr = nil
  win_id = nil
  setup_highlights()
end

M.render_turn = function(turn)
  local buf = ensure_buffer()
  local all_lines = {}
  local hl_marks = {}
  local focus_lnum = nil

  -- 1. Handle Run Header
  if turn.run_id ~= active_run_id then
    active_run_id = turn.run_id
    table.insert(hl_marks, { group = "SnoreRunHeader", start = #all_lines, count = 2, open = true })
    table.insert(all_lines, "# Run: " .. tostring(turn.run_title or turn.run_id))
    table.insert(all_lines, "")
  end

  -- 2. Build Turn Header
  table.insert(hl_marks, { group = "SnoreTurnHeader", start = #all_lines, count = 2, open = true })
  table.insert(all_lines, "## Turn: " .. tostring(turn.id))
  table.insert(all_lines, "")

  -- 3. Build Sections in MANDATED ORDER
  local sections = {
    { t = "HEADERS", c = turn.headers, g = "SnoreBlock_HEADERS", wrap = true, open = false },
    { t = "CONTEXT", is_context = true, g = "SnoreBlock_CONTEXT", open = false },
    { t = tostring(turn.request_method or "ASK"):upper(), c = turn.request, g = "SnoreBlock_ASK", wrap = false, open = true },
    { t = "REASONING_CONTENT", c = turn.reasoning_content, g = "SnoreBlock_REASONING", wrap = false, open = false },
    { t = "CONTENT", c = turn.content, g = "SnoreBlock_CONTENT", wrap = false, open = true },
    { t = "COMMANDS", c = turn.commands, g = "SnoreBlock_ASK", wrap = true, open = true },
    { t = "USAGE", c = turn.usage, g = "SnoreBlock_USAGE", wrap = true, open = false },
  }

  for _, s in ipairs(sections) do
    local block_content = {}
    if s.is_context then
      if turn.active_files and #turn.active_files > 0 then
        table.insert(block_content, "#### ACTIVE_FILES")
        for _, f in ipairs(turn.active_files) do table.insert(block_content, "- " .. f) end
        table.insert(block_content, "")
      end
      if turn.diffs and #turn.diffs > 0 then
        table.insert(block_content, "#### DIFFS")
        for _, d in ipairs(turn.diffs) do
          table.insert(block_content, "File: " .. tostring(d.file or "unknown"))
          table.insert(block_content, "```diff")
          for _, dl in ipairs(vim.split(d.patch or "", "\n")) do table.insert(block_content, dl) end
          table.insert(block_content, "```")
        end
        table.insert(block_content, "")
      end
      if not is_empty(turn.git_root) then
        table.insert(block_content, "#### REPO")
        table.insert(block_content, "Root: " .. tostring(turn.git_root))
        if not is_empty(turn.head_hash) then table.insert(block_content, "HEAD: " .. tostring(turn.head_hash)) end
        table.insert(block_content, "")
      end
    else
      local c = (s.wrap and format_json(s.c)) or s.c
      if not is_empty(c) then
        if s.wrap then
          table.insert(block_content, "```json")
          for _, l in ipairs(vim.split(tostring(c), "\n")) do table.insert(block_content, l) end
          table.insert(block_content, "```")
        else
          for _, l in ipairs(vim.split(tostring(c), "\n")) do table.insert(block_content, l) end
        end
        table.insert(block_content, "")
      end
    end

    if #block_content > 0 then
      local start_idx = #all_lines
      if s.open then focus_lnum = start_idx end
      table.insert(all_lines, "### " .. s.t)
      table.insert(all_lines, "")
      for _, l in ipairs(block_content) do table.insert(all_lines, l) end
      table.insert(hl_marks, { group = s.g, start = start_idx, count = #all_lines - start_idx, open = s.open })
    end
  end

  -- 4. Atomic Write
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  local start_line = vim.api.nvim_buf_line_count(buf)
  if start_line == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then start_line = 0 end
  vim.api.nvim_buf_set_lines(buf, start_line == 0 and 0 or -1, -1, false, all_lines)
  for _, m in ipairs(hl_marks) do
    for i = 0, m.count - 1 do
      vim.api.nvim_buf_set_extmark(buf, ns_id, start_line + m.start + i, 0, { line_hl_group = m.group })
    end
  end
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

  -- 5. Atomic Folding & Focus
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    local title = string.format(" %s: %s%s ", tostring(turn.model or "Rummy"), turn.is_complete and "complete" or "streaming", turn.finish_reason and (" (" .. turn.finish_reason .. ")") or "")
    vim.api.nvim_win_set_config(win_id, { title = title, title_pos = "center" })
    vim.api.nvim_win_call(win_id, function()
      vim.cmd("setlocal foldmethod=manual")
      if start_line > 0 then vim.cmd("silent! 1," .. start_line .. "foldclose") end
      for _, m in ipairs(hl_marks) do
        local s_abs = start_line + m.start + 1
        local e_abs = start_line + m.start + m.count
        if e_abs > s_abs then
          vim.cmd(string.format("silent! %d,%dfold", s_abs, e_abs))
          if m.open then vim.cmd(s_abs .. "foldopen") else vim.cmd(s_abs .. "foldclose") end
        end
      end
      if focus_lnum then
        vim.api.nvim_win_set_cursor(win_id, { start_line + focus_lnum + 1, 0 })
        vim.cmd("normal! zv")
      end
    end)
  end
end

M.render_run = function(run)
  for _, turn in ipairs(run.turns) do
    turn.run_id = turn.run_id or run.id
    turn.run_title = turn.run_title or run.title
    M.render_turn(turn)
  end
end

M.render_diff = function(params)
  M.render_turn({ id = "diff-" .. os.time(), request_method = "DIFF", request = "Proposed change", diffs = { params }, is_complete = true })
end

M.toggle = function()
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_close(win_id, true)
    win_id = nil
    return
  end
  ensure_buffer()
  local width, height = math.floor(vim.o.columns * 0.8), math.floor(vim.o.lines * 0.8)
  win_id = vim.api.nvim_open_win(bufnr, true, {
    relative = "editor", width = width, height = height,
    row = math.floor((vim.o.lines - height) / 2), col = math.floor((vim.o.columns - width) / 2),
    style = "minimal", border = "rounded", title = " Rummy ", title_pos = "center",
  })
  vim.api.nvim_set_option_value("foldmethod", "manual", { win = win_id })
  vim.api.nvim_set_option_value("conceallevel", 2, { win = win_id })
end

M.render = function(text, append)
  local buf = ensure_buffer()
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  local lines = vim.split(tostring(text or ""), "\n")
  if append then
    vim.api.nvim_buf_set_lines(buf, -1, -1, false, lines)
  else
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  end
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
end

M.ask = function(prompt)
  client.send_async("ask", { prompt = prompt, activeFiles = {} })
  if not (win_id and vim.api.nvim_win_is_valid(win_id)) then M.toggle() end
end
M.act = function(prompt)
  client.send_async("act", { prompt = prompt, activeFiles = {} })
  if not (win_id and vim.api.nvim_win_is_valid(win_id)) then M.toggle() end
end
M.run = function(cmd) client.send_async("run", { cmd = cmd }) end

return M
