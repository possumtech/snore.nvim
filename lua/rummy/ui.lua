local M = {}
local client = require("rummy.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("rummy_ui")
local active_run_id = nil
local turn_marks = {}       -- map of turn_id -> { start_mark, end_mark }
local run_history = {}      -- map of run_id -> array of turn objects

-- High-signal colors
local function setup_highlights()
  vim.api.nvim_set_hl(0, "RummyRunHeader", { fg = "#FFFFFF", bg = "#222222", bold = true })
  vim.api.nvim_set_hl(0, "RummyTurnHeader", { fg = "#FFFFFF", bg = "#333333", bold = true })

  -- Promoted sections — distinct colors
  vim.api.nvim_set_hl(0, "RummyBlock_REQUEST", { bg = "#002200" })  -- green: user's input
  vim.api.nvim_set_hl(0, "RummyBlock_KNOWN", { bg = "#001133" })    -- blue: model's analysis
  vim.api.nvim_set_hl(0, "RummyBlock_SUMMARY", { bg = "#220033" })  -- purple: model's conclusion

  -- Packets — neutral
  local packet_hl = { bg = "#1a1a1a" }
  vim.api.nvim_set_hl(0, "RummyBlock_HEADERS", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_ASK", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_ACT", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_CONTENT", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_REASONING", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_USAGE", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_CONTEXT", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_SYSTEM", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_HISTORY", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_COMMANDS", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_TODO", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_UNKNOWN", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_ERRORS", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_WARNINGS", packet_hl)
  vim.api.nvim_set_hl(0, "RummyBlock_INFOS", packet_hl)
end

-- Box-drawing fold markers — impossible to collide with content markdown
-- ── = turn (level 1), ─── = section (level 2), ──── = packet subsection (level 3)
function _G.RummyFoldExpr(lnum)
  local line = vim.fn.getline(lnum)
  if line:match("^── ") then return ">1" end
  if line:match("^─── ") then return ">2" end
  if line:match("^──── ") then return ">3" end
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

local function clear_buffer()
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_set_option_value("modifiable", true, { buf = bufnr })
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
    vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)
    vim.api.nvim_set_option_value("modifiable", false, { buf = bufnr })
  end
  turn_marks = {}
end

M.render_json_turn = function(run_id, data)
  if is_empty(data) then return end
  local assistant = type(data.assistant) == "table" and data.assistant or {}
  local sequence = data.sequence or data.turn

  local turn = {
    id = run_id .. "-" .. tostring(sequence ~= nil and sequence or os.time()),
    display_id = sequence,
    run_id = run_id,
    system = data.system,
    request = data.user,
    request_method = data.method,
    content = assistant.content,
    reasoning_content = assistant.reasoning_content or assistant.reasoning,
    todo = assistant.todo,
    known = assistant.known,
    unknown = assistant.unknown,
    remark = data.remark or assistant.remark,
    summary = data.summary or assistant.summary,
    errors = data.errors,
    warnings = data.warnings,
    infos = data.infos,
    usage = data.usage or assistant.usage,
    context = data.context,
    is_complete = true
  }

  -- Store turn in history
  run_history[run_id] = run_history[run_id] or {}
  table.insert(run_history[run_id], turn)

  -- If this is a different run, clear and switch
  if run_id ~= active_run_id then
    clear_buffer()
    active_run_id = run_id
  end

  M.render_turn(turn)
  M.update_title()
end

M.setup = function()
  run_history = {}
  active_run_id = nil
  clear_buffer()
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    bufnr = nil
  end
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

  -- 1. Turn Header
  table.insert(hl_marks, { group = "RummyTurnHeader", start = #all_lines, count = 2, open = true })
  table.insert(all_lines, "── Turn " .. tostring(turn.display_id or turn.id) .. " ──")
  table.insert(all_lines, "")

  -- 3. Build sections
  -- Helper: render a value into lines
  local function render_value(val, wrap)
    local lines = {}
    if val == nil or val == vim.NIL then return lines end
    local text = type(val) == "table" and vim.inspect(val) or tostring(val)
    if text == "" or text == "null" or text == "{}" then return lines end
    if wrap then
      table.insert(lines, "```json")
    end
    for _, l in ipairs(vim.split(text, "\n")) do table.insert(lines, l) end
    if wrap then
      table.insert(lines, "```")
    end
    table.insert(lines, "")
    return lines
  end

  -- Helper: add a level-3 section (─── TITLE ───)
  local function add_section(title, content_lines, hl_group, open)
    if #content_lines == 0 then return end
    local start_idx = #all_lines
    if open then focus_lnum = start_idx end
    table.insert(all_lines, "─── " .. title .. " ───")
    table.insert(all_lines, "")
    for _, l in ipairs(content_lines) do table.insert(all_lines, l) end
    table.insert(hl_marks, { group = hl_group, start = start_idx, count = #all_lines - start_idx, open = open })
  end

  -- Helper: add a level-4 packet (──── TITLE ────) into a lines accumulator
  local function add_packet(acc, title, val, wrap)
    local lines = render_value(val, wrap)
    if #lines == 0 then return end
    table.insert(acc, "──── " .. title .. " ────")
    table.insert(acc, "")
    for _, l in ipairs(lines) do table.insert(acc, l) end
  end

  -- Promoted sections: the daily-driver view
  local request_title = tostring(turn.request_method or "ASK"):upper()
  add_section(request_title, render_value(turn.request, false), "RummyBlock_REQUEST", true)
  add_section("KNOWN", render_value(turn.known, false), "RummyBlock_KNOWN", false)
  add_section("SUMMARY", render_value(turn.summary, false), "RummyBlock_SUMMARY", true)

  -- Packets: everything else, collapsed by default
  local packet_lines = {}
  add_packet(packet_lines, "HEADERS", turn.headers, true)
  add_packet(packet_lines, "SYSTEM", turn.system, false)
  add_packet(packet_lines, "TODO", turn.todo, true)
  add_packet(packet_lines, "UNKNOWN", turn.unknown, false)
  add_packet(packet_lines, "REASONING", turn.reasoning_content, false)
  add_packet(packet_lines, "CONTENT", turn.content, false)
  add_packet(packet_lines, "REMARK", turn.remark, false)

  -- Context with diffs/repo sub-sections
  local context_lines = render_value(turn.context, false)
  if turn.diffs and type(turn.diffs) == "table" and #turn.diffs > 0 then
    for _, d in ipairs(turn.diffs) do
      if type(d) == "table" and not is_empty(d.patch) then
        table.insert(context_lines, "File: " .. tostring(d.file or "unknown"))
        table.insert(context_lines, "```diff")
        for _, dl in ipairs(vim.split(tostring(d.patch), "\n")) do table.insert(context_lines, dl) end
        table.insert(context_lines, "```")
      end
    end
    table.insert(context_lines, "")
  end
  if not is_empty(turn.git_root) then
    table.insert(context_lines, "Root: " .. tostring(turn.git_root))
    if not is_empty(turn.head_hash) then table.insert(context_lines, "HEAD: " .. tostring(turn.head_hash)) end
    table.insert(context_lines, "")
  end
  if #context_lines > 0 then
    table.insert(packet_lines, "──── CONTEXT ────")
    table.insert(packet_lines, "")
    for _, l in ipairs(context_lines) do table.insert(packet_lines, l) end
  end

  add_packet(packet_lines, "HISTORY", turn.full_history, true)
  add_packet(packet_lines, "ERRORS", turn.errors, true)
  add_packet(packet_lines, "WARNINGS", turn.warnings, true)
  add_packet(packet_lines, "INFOS", turn.infos, true)
  add_packet(packet_lines, "COMMANDS", turn.commands, true)
  add_packet(packet_lines, "USAGE", turn.usage, true)

  add_section("PACKETS", packet_lines, "RummyBlock_CONTEXT", false)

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
  if win_id and vim.api.nvim_win_is_valid(win_id) and vim.api.nvim_win_get_buf(win_id) == buf then
    local display = client.get_model_display()
    local title = string.format(" %s: Turn %s ", tostring(display), tostring(turn.display_id or turn.id))
    vim.api.nvim_win_set_config(win_id, { title = title, title_pos = "center" })
    
    vim.api.nvim_win_call(win_id, function()
      -- Force expr folding
      vim.wo.foldmethod = "expr"
      vim.wo.foldexpr = "v:lua.RummyFoldExpr(v:lnum)"
      vim.wo.foldenable = true
      vim.cmd("normal! zx")
      vim.cmd("normal! zM")

      -- Use search-based cursor placement — immune to off-by-one and stale line counts
      local last_line = vim.api.nvim_buf_line_count(buf)

      -- Open the CURRENT turn header
      for i = start_line + 1, math.min(start_line + #all_lines, last_line) do
        local text = vim.api.nvim_buf_get_lines(buf, i - 1, i, false)[1]
        if text and text:match("^── Turn") then
          vim.api.nvim_win_set_cursor(0, { i, 0 })
          vim.cmd("normal! zv")
          break
        end
      end

      -- Open sections marked open (REQUEST, SUMMARY, etc.)
      for _, m in ipairs(hl_marks) do
        if m.open then
          local target = start_line + m.start + 1
          if target >= 1 and target <= last_line then
            vim.api.nvim_win_set_cursor(0, { target, 0 })
            vim.cmd("normal! zv")
          end
        end
      end

      -- Final focus position
      if focus_lnum then
        local target = start_line + focus_lnum + 1
        if target >= 1 and target <= last_line then
          vim.api.nvim_win_set_cursor(0, { target, 0 })
          vim.cmd("normal! zv")
        end
      end
    end)
  end
end

M.update_title = function()
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    local display = client.get_model_display()
    vim.api.nvim_win_set_config(win_id, { title = " " .. tostring(display) .. " ", title_pos = "center" })
  end
end

M.show_run = function(run_id)
  local turns = run_history[run_id]
  if not turns or #turns == 0 then
    vim.notify("Rummy: No history for this run", vim.log.levels.INFO)
    return
  end
  clear_buffer()
  active_run_id = run_id
  for _, turn in ipairs(turns) do
    M.render_turn(turn)
  end
  M.update_title()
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
  local display = client.get_model_display()
  win_id = vim.api.nvim_open_win(bufnr, true, {
    relative = "editor", width = width, height = height,
    row = math.floor((vim.o.lines - height) / 2), col = math.floor((vim.o.columns - width) / 2),
    style = "minimal", border = "rounded", title = " " .. tostring(display) .. " ", title_pos = "center",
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
