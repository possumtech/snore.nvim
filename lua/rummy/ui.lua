local M = {}
local client = require("rummy.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("rummy_ui")
local active_run_id = nil
local turn_marks = {} -- map of turn_id -> { start_mark, end_mark }

-- High-signal colors
local function setup_highlights()
  vim.api.nvim_set_hl(0, "RummyRunHeader", { fg = "#FFFFFF", bg = "#222222", bold = true })
  vim.api.nvim_set_hl(0, "RummyTurnHeader", { fg = "#FFFFFF", bg = "#333333", bold = true })
  
  -- Section specific block backgrounds (solid)
  vim.api.nvim_set_hl(0, "RummyBlock_HEADERS", { bg = "#000044" })
  vim.api.nvim_set_hl(0, "RummyBlock_ASK", { bg = "#002200" })
  vim.api.nvim_set_hl(0, "RummyBlock_ACT", { bg = "#002200" })
  vim.api.nvim_set_hl(0, "RummyBlock_CONTENT", { bg = "#220022" })
  vim.api.nvim_set_hl(0, "RummyBlock_REASONING", { bg = "#331100" })
  vim.api.nvim_set_hl(0, "RummyBlock_USAGE", { bg = "#330000" })
  vim.api.nvim_set_hl(0, "RummyBlock_CONTEXT", { bg = "#111111" })
  vim.api.nvim_set_hl(0, "RummyBlock_SYSTEM", { bg = "#001122" })
  vim.api.nvim_set_hl(0, "RummyBlock_HISTORY", { bg = "#111111" })
  vim.api.nvim_set_hl(0, "RummyBlock_REQUEST", { bg = "#002200" })
  vim.api.nvim_set_hl(0, "RummyBlock_COMMANDS", { bg = "#002200" })
end

function _G.RummyFoldExpr(lnum)
  local line = vim.fn.getline(lnum)
  if line:match("^# ") then return ">1" end
  if line:match("^## ") then return ">2" end
  if line:match("^### ") then return ">3" end
  if line:match("^#### ") then return ">4" end
  
  -- If line is empty or just whitespace, keep it with the current fold
  if line:match("^%s*$") then return "=" end
  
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
M.render_json_turn = function(run_id, data)
  if is_empty(data) then return end
  local assistant = type(data.assistant) == "table" and data.assistant or {}

  local turn = {
    id = run_id .. "-" .. tostring(data.sequence or data.turn or os.time()),
    display_id = data.sequence or data.turn,
    run_id = run_id,
    system = data.system,
    request = data.user,
    content = assistant.content, -- Raw truth for diagnosis
    reasoning_content = assistant.reasoning,
    -- Strictly use server-provided JSON fields. No fallbacks.
    response = data.response or assistant.response, 
    short = data.short or assistant.short,
    context = data.context, -- Pass raw context object for XML rendering
    is_complete = true
  }
  M.render_turn(turn)
end

M.setup = function()
  active_run_id = nil
  turn_marks = {}
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_set_option_value("modifiable", true, { buf = bufnr })
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
    vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)
    vim.api.nvim_set_option_value("modifiable", false, { buf = bufnr })
  else
    bufnr = nil
  end
  -- Also find by name just in case bufnr was lost
  local existing = vim.fn.bufnr("Rummy History")
  if existing ~= -1 and existing ~= bufnr then
    vim.api.nvim_buf_delete(existing, { force = true })
  end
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
    table.insert(hl_marks, { group = "RummyRunHeader", start = #all_lines, count = 2, open = true })
    table.insert(all_lines, "# Run: " .. tostring(turn.run_title or turn.run_id))
    table.insert(all_lines, "")
  end

  -- 2. Build Turn Header
  table.insert(hl_marks, { group = "RummyTurnHeader", start = #all_lines, count = 2, open = true })
  table.insert(all_lines, "## Turn: " .. tostring(turn.display_id or turn.id))
  table.insert(all_lines, "")

  -- 3. Build Sections
  local sections = {
    { t = "HEADERS", c = turn.headers, g = "RummyBlock_HEADERS", wrap = true, open = false },
    { t = "SYSTEM", c = turn.system, g = "RummyBlock_SYSTEM", wrap = false, open = false },
    { t = "CONTEXT", is_context = true, g = "RummyBlock_CONTEXT", open = false },
    { t = "HISTORY", c = turn.full_history, g = "RummyBlock_HISTORY", wrap = true, open = false },
    { t = tostring(turn.request_method or "ASK"):upper(), c = turn.request, g = "RummyBlock_REQUEST", wrap = false, open = false },
    { t = "REASONING", c = turn.reasoning_content, g = "RummyBlock_REASONING", wrap = false, open = false },
    { t = "CONTENT", c = turn.content, g = "RummyBlock_CONTENT", wrap = false, open = true },
    { t = "RESPONSE", c = turn.response, g = "RummyBlock_REASONING", wrap = false, open = false },
    { t = "SHORT", c = turn.short, g = "RummyBlock_CONTENT", wrap = false, open = true },
    { t = "COMMANDS", c = turn.commands, g = "RummyBlock_COMMANDS", wrap = true, open = false },
    { t = "USAGE", c = turn.usage, g = "RummyBlock_USAGE", wrap = true, open = false },
  }

  for _, s in ipairs(sections) do
    local block_content = {}
    if s.is_context then
      if type(turn.context) == "table" then
        table.insert(block_content, "<context>")
        
        if not is_empty(turn.context.persona) then
          table.insert(block_content, string.format("  <persona>%s</persona>", tostring(turn.context.persona)))
        end

        if type(turn.context.skills) == "table" and #turn.context.skills > 0 then
          table.insert(block_content, "  <skills>")
          for _, sname in ipairs(turn.context.skills) do
            table.insert(block_content, string.format("    <skill name=\"%s\" />", tostring(sname)))
          end
          table.insert(block_content, "  </skills>")
        end

        if type(turn.context.files) == "table" and #turn.context.files > 0 then
          table.insert(block_content, "  <files>")
          for _, f in ipairs(turn.context.files) do
            local attrs = ""
            if not is_empty(f.path) then attrs = attrs .. string.format(' path="%s"', tostring(f.path)) end
            if not is_empty(f.status) then attrs = attrs .. string.format(' status="%s"', tostring(f.status)) end
            
            if is_empty(f.content) then
              table.insert(block_content, string.format("    <file%s />", attrs))
            else
              table.insert(block_content, string.format("    <file%s>", attrs))
              for _, fl in ipairs(vim.split(tostring(f.content), "\n")) do
                table.insert(block_content, "      " .. fl)
              end
              table.insert(block_content, "    </file>")
            end
          end
          table.insert(block_content, "  </files>")
        end
        
        table.insert(block_content, "</context>")
      end

      if turn.diffs and type(turn.diffs) == "table" and #turn.diffs > 0 then
        table.insert(block_content, "#### DIFFS")
        for _, d in ipairs(turn.diffs) do
          if type(d) == "table" and not is_empty(d.patch) then
            table.insert(block_content, "File: " .. tostring(d.file or "unknown"))
            table.insert(block_content, "```diff")
            for _, dl in ipairs(vim.split(tostring(d.patch), "\n")) do table.insert(block_content, dl) end
            table.insert(block_content, "```")
          end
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

  -- 4. Atomic Write (Replace or Append)
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  local start_line, end_line
  local mark = turn_marks[turn.id]
  if mark then
    -- Replace existing turn
    local s_pos = vim.api.nvim_buf_get_extmark_by_id(buf, ns_id, mark.start, {})
    local e_pos = vim.api.nvim_buf_get_extmark_by_id(buf, ns_id, mark.end_mark, {})
    start_line, end_line = s_pos[1], e_pos[1]
    vim.api.nvim_buf_set_lines(buf, start_line, end_line, false, all_lines)
    -- Refresh markers for subsequent updates
    vim.api.nvim_buf_del_extmark(buf, ns_id, mark.start)
    vim.api.nvim_buf_del_extmark(buf, ns_id, mark.end_mark)
  else
    -- Append new turn
    start_line = vim.api.nvim_buf_line_count(buf)
    if start_line == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then start_line = 0 end
    vim.api.nvim_buf_set_lines(buf, start_line == 0 and 0 or -1, -1, false, all_lines)
  end

  local new_start = vim.api.nvim_buf_set_extmark(buf, ns_id, start_line, 0, {})
  local new_end = vim.api.nvim_buf_set_extmark(buf, ns_id, start_line + #all_lines, 0, {})
  turn_marks[turn.id] = { start = new_start, end_mark = new_end }

  for _, m in ipairs(hl_marks) do
    for i = 0, m.count - 1 do
      vim.api.nvim_buf_set_extmark(buf, ns_id, start_line + m.start + i, 0, { line_hl_group = m.group })
    end
  end
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

  -- 5. Atomic Folding & Focus
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    local title = string.format(" %s: Turn %s ", tostring(turn.model or "Rummy"), tostring(turn.display_id or turn.id))
    vim.api.nvim_win_set_config(win_id, { title = title, title_pos = "center" })
    
    vim.api.nvim_win_call(win_id, function()
      -- Force expr folding
      vim.wo.foldmethod = "expr"
      vim.wo.foldexpr = "v:lua.RummyFoldExpr(v:lnum)"
      vim.wo.foldenable = true
      
      -- Recalculate all folds
      vim.cmd("normal! zx")
      
      -- Close all folds first
      vim.cmd("normal! zM")
      
      -- 1. If there is previous history, ensure it stays closed
      -- (zM already closed it, and we only open what we need)

      -- 2. Open the CURRENT turn header (Level 2)
      local current_turn_header_line = start_line + 3 -- Adjust for Run header
      if start_line == 0 then current_turn_header_line = 3 end
      
      -- Robustly find the turn header
      for i = start_line + 1, start_line + #all_lines do
        local line = vim.api.nvim_buf_get_lines(buf, i-1, i, false)[1]
        if line and line:match("^## Turn") then
          vim.api.nvim_win_set_cursor(win_id, { i, 0 })
          vim.cmd("normal! zv")
          break
        end
      end

      -- 3. Open the main interaction sections (Level 3)
      for _, m in ipairs(hl_marks) do
        if m.open then
          local abs_line = start_line + m.start + 1
          vim.api.nvim_win_set_cursor(win_id, { abs_line, 0 })
          vim.cmd("normal! zv")
        end
      end

      if focus_lnum then
        vim.api.nvim_win_set_cursor(win_id, { start_line + focus_lnum + 1, 0 })
        vim.cmd("normal! zv")
      end
    end)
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
  vim.api.nvim_set_option_value("foldmethod", "expr", { win = win_id })
  vim.api.nvim_set_option_value("foldexpr", "v:lua.RummyFoldExpr(v:lnum)", { win = win_id })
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
