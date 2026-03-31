local M = {}
local client = require("rummy.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("rummy_ui")
local active_run_id = nil
local turn_marks = {}       -- map of turn_id -> { start_mark, end_mark }
local run_history = {}      -- map of run_id -> array of turn objects

local function setup_highlights()
  local function hl(name, opts)
    opts.default = true
    vim.api.nvim_set_hl(0, name, opts)
  end

  hl("RummyRunHeader", { fg = "#FFFFFF", bg = "#222222", bold = true })
  hl("RummyTurnHeader", { fg = "#FFFFFF", bg = "#333333", bold = true })

  -- Promoted sections — distinct colors
  hl("RummyBlock_REQUEST", { bg = "#002200" })
  hl("RummyBlock_KNOWN", { bg = "#001133" })
  hl("RummyBlock_SUMMARY", { bg = "#220033" })

  -- Packets — neutral
  local p = { bg = "#1a1a1a" }
  for _, name in ipairs({
    "HEADERS", "ASK", "ACT", "CONTENT", "REASONING", "USAGE",
    "CONTEXT", "SYSTEM", "HISTORY", "COMMANDS", "TODO", "UNKNOWN",
    "ERRORS", "WARNINGS", "INFOS",
  }) do
    hl("RummyBlock_" .. name, p)
  end
end

-- Box-drawing fold markers — impossible to collide with content markdown
-- ── = turn (level 1), ─── = section (level 2), ──── = packet subsection (level 3)
function _G.RummyFoldExpr(lnum)
  local line = vim.fn.getline(lnum)
  if line:match("^───── ") then return ">4" end
  if line:match("^──── ") then return ">3" end
  if line:match("^─── ") then return ">2" end
  if line:match("^── ") then return ">1" end
  if line:match("^%s*$") then return "=" end
  return "="
end

local function setup_buf(buf)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_set_option_value("filetype", "markdown", { buf = buf })
  vim.api.nvim_buf_set_name(buf, "Rummy History")
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  vim.keymap.set("n", "q", function() M.toggle() end, { buffer = buf, silent = true })
  vim.keymap.set("n", "<Esc>", function() M.toggle() end, { buffer = buf, silent = true })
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

-- Render the full run state from a run/state notification.
-- Replaces the modal content with the current state snapshot.
M.render_run_state = function(run_id, state)
  if is_empty(state) then return end

  local turn = {
    id = run_id .. "-" .. tostring(state.turn or os.time()),
    display_id = state.turn,
    run_id = run_id,
    summary = state.summary,
    unknowns = state.unknowns,
    history = state.history,
    proposed = state.proposed,
    telemetry = state.telemetry,
    status = state.status,
  }

  -- Store state per run for switching
  run_history[run_id] = { turn }

  -- If this is a different run, clear and switch
  if run_id ~= active_run_id then
    clear_buffer()
    active_run_id = run_id
  else
    -- Same run — replace content
    clear_buffer()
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

  -- Single gate for all text entering the buffer. Splits embedded newlines.
  -- \r is already stripped by normalize() at the JSON boundary.
  local function emit(target, text)
    for _, l in ipairs(vim.split(tostring(text), "\n")) do
      table.insert(target, l)
    end
  end

  -- Render a value into safe lines
  local function render_value(val, wrap)
    local lines = {}
    if val == nil or val == vim.NIL then return lines end
    local text
    if type(val) == "table" then
      text = vim.inspect(val)
    else
      text = tostring(val)
    end
    if text == "" or text == "null" or text == "{}" or text == "{ }" then return lines end
    if wrap then table.insert(lines, "```") end
    emit(lines, text)
    if wrap then table.insert(lines, "```") end
    table.insert(lines, "")
    return lines
  end

  -- Add a level-3 section (─── TITLE ───)
  local function add_section(title, content_lines, hl_group, open)
    if #content_lines == 0 then return end
    local start_idx = #all_lines
    if open then focus_lnum = start_idx end
    table.insert(all_lines, "─── " .. title .. " ───")
    table.insert(all_lines, "")
    for _, l in ipairs(content_lines) do table.insert(all_lines, l) end
    table.insert(hl_marks, { group = hl_group, start = start_idx, count = #all_lines - start_idx, open = open })
  end

  -- Add a level-4 packet (──── TITLE ────) into a lines accumulator
  local function add_packet(acc, title, val, wrap)
    local lines = render_value(val, wrap)
    if #lines == 0 then return end
    table.insert(acc, "──── " .. title .. " ────")
    table.insert(acc, "")
    for _, l in ipairs(lines) do table.insert(acc, l) end
  end

  -- 1. Turn Header
  table.insert(hl_marks, { group = "RummyTurnHeader", start = #all_lines, count = 2, open = true })
  table.insert(all_lines, "── " .. tostring(turn.run_id or "run") .. " [" .. tostring(turn.display_id or "?") .. "] " .. tostring(turn.status or "") .. " ──")
  table.insert(all_lines, "")

  -- Promoted sections
  add_section("SUMMARY", render_value(turn.summary, false), "RummyBlock_SUMMARY", true)

  -- Render history as structured list
  local history_lines = {}
  if turn.history and type(turn.history) == "table" then
    for _, item in ipairs(turn.history) do
      if type(item) ~= "table" then goto continue end
      local tool = tostring(item.tool or "?")
      local target = tostring(item.target or "")
      local status = tostring(item.status or "")
      local prefix = "[" .. tool .. "] " .. target
      if status ~= "" then prefix = prefix .. " (" .. status .. ")" end
      emit(history_lines, prefix)
      if item.value and item.value ~= "" then
        emit(history_lines, "  " .. tostring(item.value):sub(1, 200))
      end
      ::continue::
    end
    if #history_lines > 0 then table.insert(history_lines, "") end
  end

  -- Packets
  local packet_lines = {}
  if #history_lines > 0 then
    table.insert(packet_lines, "──── HISTORY ────")
    table.insert(packet_lines, "")
    for _, l in ipairs(history_lines) do table.insert(packet_lines, l) end
  end
  add_packet(packet_lines, "PROPOSED", turn.proposed, true)
  add_packet(packet_lines, "TELEMETRY", turn.telemetry, true)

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
        if text and text:match("^── ") and not text:match("^─── ") then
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
    require("rummy.client").notify("No history for this run")
    return
  end
  clear_buffer()
  active_run_id = run_id
  for _, turn in ipairs(turns) do
    M.render_turn(turn)
  end
  M.update_title()
end

-- Render full run detail from getRun response.
-- Structure:
--   ── runalias → Turn #: status        (collapsed)
--   last_user_prompt                     (expanded, inline)
--   last_summary                         (expanded, inline)
--   ─── context                          (collapsed)
--   ──── telemetry                       (collapsed)
--   ──── reasoning                       (collapsed)
--   ──── content                         (collapsed)
--   ──── history                         (expanded)
--   ───── tool: path                     (collapsed)
M.render_run_detail = function(detail)
  if is_empty(detail) then return end

  local buf = ensure_buffer()
  clear_buffer()
  active_run_id = detail.run

  local lines = {}
  local open_ranges = {} -- { start, stop } ranges to unfold

  local function emit(text)
    for _, l in ipairs(vim.split(tostring(text), "\n")) do
      table.insert(lines, l)
    end
  end

  -- ── run header (level 1, collapsed)
  local header = "── " .. tostring(detail.run) .. " → Turn " .. tostring(detail.turn or "?") .. ": " .. tostring(detail.status or "?") .. " ──"
  emit(header)
  emit("")

  -- last_user_prompt (expanded, inline — not a fold section)
  local prompt_start = #lines
  if not is_empty(detail.last_user_prompt) then
    emit(detail.last_user_prompt)
    emit("")
  end

  -- last_summary (expanded, inline)
  if not is_empty(detail.last_summary) then
    emit(detail.last_summary)
    emit("")
  end
  table.insert(open_ranges, { prompt_start + 1, #lines })

  -- ─── context (level 2, collapsed)
  local ctx = detail.context or {}

  emit("─── context ───")
  emit("")

  -- ──── telemetry (level 3, collapsed)
  if not is_empty(ctx.telemetry) then
    emit("──── telemetry ────")
    emit("")
    local tel = ctx.telemetry
    if tel.prompt_tokens then emit("prompt_tokens: " .. tostring(tel.prompt_tokens)) end
    if tel.completion_tokens then emit("completion_tokens: " .. tostring(tel.completion_tokens)) end
    if tel.total_tokens then emit("total_tokens: " .. tostring(tel.total_tokens)) end
    if tel.cost then emit("cost: $" .. string.format("%.6f", tel.cost)) end
    emit("")
  end

  -- ──── reasoning (level 3, collapsed)
  if not is_empty(ctx.reasoning) then
    emit("──── reasoning ────")
    emit("")
    for _, r in ipairs(ctx.reasoning) do
      emit("[turn " .. tostring(r.turn) .. "] " .. tostring(r.path))
      if not is_empty(r.value) then emit(r.value) end
      emit("")
    end
  end

  -- ──── content (level 3, collapsed)
  if not is_empty(ctx.content) then
    emit("──── content ────")
    emit("")
    for _, c in ipairs(ctx.content) do
      emit("[turn " .. tostring(c.turn) .. "] " .. tostring(c.path))
      if not is_empty(c.value) then emit(c.value) end
      emit("")
    end
  end

  -- ──── history (level 3, expanded)
  if not is_empty(ctx.history) then
    local hist_start = #lines
    emit("──── history ────")
    emit("")
    for _, h in ipairs(ctx.history) do
      local scheme = h.scheme or "?"
      local status = h.status or ""
      local turn = h.turn or ""

      -- Build a readable one-line header
      local title = scheme
      if turn ~= "" then title = title .. " [" .. tostring(turn) .. "]" end
      if status ~= "" and status ~= "info" then title = title .. " (" .. status .. ")" end

      -- Preview: first 80 chars of value for the fold line
      local preview = ""
      if not is_empty(h.value) then
        preview = " — " .. tostring(h.value):gsub("\n", " "):sub(1, 80)
      end

      emit("───── " .. title .. preview .. " ─────")
      emit("")
      if not is_empty(h.value) then
        emit(h.value)
        emit("")
      end
      if not is_empty(h.meta) then
        emit("```")
        emit(vim.inspect(h.meta))
        emit("```")
        emit("")
      end
    end
    table.insert(open_ranges, { hist_start + 1, #lines })
  end

  -- Write to buffer
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

  -- Open modal if not visible
  if not win_id or not vim.api.nvim_win_is_valid(win_id) then
    M.toggle()
  end

  -- Apply folding
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    local title = " " .. tostring(detail.run) .. " "
    vim.api.nvim_win_set_config(win_id, { title = title, title_pos = "center" })
    vim.api.nvim_win_call(win_id, function()
      vim.wo.foldmethod = "expr"
      vim.wo.foldexpr = "v:lua.RummyFoldExpr(v:lnum)"
      vim.wo.foldenable = true
      vim.cmd("normal! zx")
      vim.cmd("normal! zM")

      -- Open the run header
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      vim.cmd("normal! zv")

      -- Open ranges marked as expanded (prompt/summary, history)
      for _, range in ipairs(open_ranges) do
        if range[1] >= 1 and range[1] <= vim.api.nvim_buf_line_count(buf) then
          vim.api.nvim_win_set_cursor(0, { range[1], 0 })
          vim.cmd("normal! zv")
        end
      end

      -- Cursor to top
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
    end)
  end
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
  vim.api.nvim_set_option_value("wrap", true, { win = win_id })
  vim.api.nvim_set_option_value("scrolloff", 3, { win = win_id })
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
