local M = {}
local client = require("rummy.client")

local win_id = nil
local bufnr = nil
local ns_id = vim.api.nvim_create_namespace("rummy_ui")
local active_run_id = nil

local function setup_highlights()
  local function hl(name, opts)
    opts.default = true
    vim.api.nvim_set_hl(0, name, opts)
  end

  hl("RummyRunHeader", { fg = "#FFFFFF", bg = "#222222", bold = true })
  hl("RummyBlock_SUMMARY", { bg = "#220033" })
  hl("RummyBlock_PROMPT", { bg = "#002200" })
  hl("RummyBlock_CONTEXT", { bg = "#001133" })

  local p = { bg = "#1a1a1a" }
  for _, name in ipairs({
    "TELEMETRY", "REASONING", "CONTENT", "HISTORY",
  }) do
    hl("RummyBlock_" .. name, p)
  end
end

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
end

-- ── Single renderer: getRun detail ──────────────────────────────────

M.render_run_detail = function(detail)
  if is_empty(detail) then return end

  local buf = ensure_buffer()
  clear_buffer()
  active_run_id = detail.run

  local lines = {}
  local open_ranges = {}
  local hl_ranges = {} -- { start, count, group }

  local function emit(text)
    for _, l in ipairs(vim.split(tostring(text), "\n")) do
      table.insert(lines, l)
    end
  end

  local function section_start() return #lines end
  local function section_end(start, group)
    if #lines > start then
      table.insert(hl_ranges, { start = start, count = #lines - start, group = group })
    end
  end

  -- ── run header (level 1)
  local hdr_start = section_start()
  emit("── " .. tostring(detail.run) .. " → Turn " .. tostring(detail.turn or "?") .. ": " .. tostring(detail.status or "?") .. " ──")
  emit("")
  section_end(hdr_start, "RummyRunHeader")

  -- last_user_prompt (inline, expanded)
  local prompt_start = #lines
  if not is_empty(detail.last_user_prompt) then
    local ps = section_start()
    emit(detail.last_user_prompt)
    emit("")
    section_end(ps, "RummyBlock_PROMPT")
  end

  -- last_summary (inline, expanded)
  if not is_empty(detail.last_summary) then
    local ss = section_start()
    emit(detail.last_summary)
    emit("")
    section_end(ss, "RummyBlock_SUMMARY")
  end
  table.insert(open_ranges, { prompt_start + 1, #lines })

  -- ─── context (level 2, collapsed)
  local ctx = detail.context or {}
  local ctx_start = section_start()

  emit("─── context ───")
  emit("")

  -- ──── telemetry (level 3, collapsed)
  if not is_empty(ctx.telemetry) then
    emit("──── telemetry ────")
    emit("")
    local tel = ctx.telemetry
    if type(tel.prompt_tokens) == "number" then emit("prompt_tokens: " .. tel.prompt_tokens) end
    if type(tel.completion_tokens) == "number" then emit("completion_tokens: " .. tel.completion_tokens) end
    if type(tel.total_tokens) == "number" then emit("total_tokens: " .. tel.total_tokens) end
    if type(tel.cost) == "number" then emit("cost: $" .. string.format("%.6f", tel.cost)) end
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
      if type(h) ~= "table" then goto next_hist end
      local scheme = (h.scheme ~= vim.NIL and h.scheme) or "?"
      local status = (h.status ~= vim.NIL and h.status) or ""
      local turn = (h.turn ~= vim.NIL and h.turn) or ""

      local title = tostring(scheme)
      if turn ~= "" then title = title .. " [" .. tostring(turn) .. "]" end
      if status ~= "" and status ~= "info" then title = title .. " (" .. status .. ")" end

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
      ::next_hist::
    end
    table.insert(open_ranges, { hist_start + 1, #lines })
  end

  section_end(ctx_start, "RummyBlock_CONTEXT")

  -- Write
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  -- Apply highlights
  for _, r in ipairs(hl_ranges) do
    for i = 0, r.count - 1 do
      vim.api.nvim_buf_set_extmark(buf, ns_id, r.start + i, 0, { line_hl_group = r.group })
    end
  end

  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

  -- Open modal if not visible
  if not win_id or not vim.api.nvim_win_is_valid(win_id) then
    M.toggle()
  end

  -- Folding
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    vim.api.nvim_win_set_config(win_id, { title = " " .. tostring(detail.run) .. " ", title_pos = "center" })
    vim.api.nvim_win_call(win_id, function()
      vim.wo.foldmethod = "expr"
      vim.wo.foldexpr = "v:lua.RummyFoldExpr(v:lnum)"
      vim.wo.foldenable = true
      vim.cmd("normal! zx")
      vim.cmd("normal! zM")

      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      vim.cmd("normal! zv")

      for _, range in ipairs(open_ranges) do
        if range[1] >= 1 and range[1] <= vim.api.nvim_buf_line_count(buf) then
          vim.api.nvim_win_set_cursor(0, { range[1], 0 })
          vim.cmd("normal! zv")
        end
      end

      vim.api.nvim_win_set_cursor(0, { 1, 0 })
    end)
  end
end

-- Compat: convert run/state notification shape to getRun detail shape.
-- Used by tests and on_run_state when the modal isn't fetching from server.
M.render_run_state = function(run_id, state)
  if is_empty(state) then return end
  local history = {}
  if state.history and type(state.history) == "table" then
    for _, item in ipairs(state.history) do
      if type(item) == "table" then
        local path = (item.path ~= vim.NIL and item.path) or ""
        local tool = (item.tool ~= vim.NIL and item.tool) or nil
        local scheme = path:match("^(.-)://") or tool or "?"
        table.insert(history, {
          scheme = scheme,
          path = path,
          status = (item.status ~= vim.NIL and item.status) or "",
          value = (item.value ~= vim.NIL and item.value) or nil,
          meta = (item.meta ~= vim.NIL and item.meta) or nil,
          turn = (item.turn ~= vim.NIL and item.turn) or state.turn,
        })
      end
    end
  end
  M.render_run_detail({
    run = run_id,
    turn = state.turn,
    status = state.status,
    last_user_prompt = "",
    last_summary = state.summary or "",
    context = {
      telemetry = state.telemetry or {},
      reasoning = {},
      content = {},
      history = history,
    },
  })
end

-- ── State updates (no buffer writes) ────────────────────────────────

-- Called on run/state notifications and RPC responses.
-- Tracks the active run. If the modal is open, re-fetches getRun for authoritative data.
M.on_run_state = function(run_id, state)
  if is_empty(state) then return end
  active_run_id = run_id
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    client.send("getRun", { run = run_id })
  end
end

M.update_title = function()
  if win_id and vim.api.nvim_win_is_valid(win_id) then
    local display = client.get_model_display()
    vim.api.nvim_win_set_config(win_id, { title = " " .. tostring(display) .. " ", title_pos = "center" })
  end
end

-- ── Setup / Toggle ──────────────────────────────────────────────────

M.setup = function()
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

  -- Fetch current run if the buffer is empty
  local run = client.get_current_run()
  if run then
    client.send("getRun", { run = run })
  end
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
  client.send_async("ask", { prompt = prompt, projectBufferFiles = {} })
  if not (win_id and vim.api.nvim_win_is_valid(win_id)) then M.toggle() end
end
M.act = function(prompt)
  client.send_async("act", { prompt = prompt, projectBufferFiles = {} })
  if not (win_id and vim.api.nvim_win_is_valid(win_id)) then M.toggle() end
end
M.run = function(cmd) client.send_async("run", { cmd = cmd }) end

return M
