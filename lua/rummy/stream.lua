-- Streaming command output within a run tab.
-- Executes sh/env commands, streams output to buffer and server.

local M = {}
local client = require("rummy.client")
local ns_id = vim.api.nvim_create_namespace("rummy_stream")

local BATCH_MS = 100
local active_streams = {} -- path → stream handle

-- ── Stream handle lifecycle ─────────────────────────────────────────

M.create = function(run, path, command)
  if not run or not command or command == "" then return nil end

  local run_tab = require("rummy.run_tab")
  local waterfall_win = run_tab.get_waterfall_win(run)

  -- Create buffer
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  vim.api.nvim_buf_set_name(buf, "rummy://stream/" .. path:gsub("[:/%%]", "_"))

  -- Open split below waterfall (or in current window if no run tab)
  local prev_win = vim.api.nvim_get_current_win()
  local win
  if waterfall_win then
    vim.api.nvim_set_current_win(waterfall_win)
    vim.cmd("belowright 10split")
    win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win, buf)
  else
    vim.cmd("10split")
    win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win, buf)
  end
  -- Restore focus to where the user was (likely the input buffer)
  if vim.api.nvim_win_is_valid(prev_win) then
    vim.api.nvim_set_current_win(prev_win)
  end

  -- Window cosmetics
  vim.api.nvim_set_option_value("wrap", true, { win = win })
  vim.api.nvim_set_option_value("number", false, { win = win })
  vim.api.nvim_set_option_value("relativenumber", false, { win = win })
  vim.api.nvim_set_option_value("signcolumn", "no", { win = win })
  vim.api.nvim_set_option_value("cursorline", false, { win = win })
  vim.api.nvim_set_option_value("winbar", " sh: " .. command .. " ◌ ", { win = win })

  local handle = {
    buf = buf,
    win = win,
    run = run,
    path = path,
    command = command,
    job_id = nil,
    aborted = false,
    pending_chunks = { stdout = {}, stderr = {} },
    timer = nil,
    start_time = vim.uv.hrtime(),
  }

  active_streams[path] = handle

  -- Batch timer — flush pending chunks every BATCH_MS
  handle.timer = vim.uv.new_timer()
  handle.timer:start(BATCH_MS, BATCH_MS, vim.schedule_wrap(function()
    flush_chunks(handle)
  end))

  -- Start the job
  handle.job_id = vim.fn.jobstart({ "sh", "-c", command }, {
    stdout_buffered = false,
    stderr_buffered = false,
    on_stdout = function(_, data)
      if handle.aborted then return end
      for _, line in ipairs(data) do
        if line ~= "" then
          table.insert(handle.pending_chunks.stdout, line)
        end
      end
    end,
    on_stderr = function(_, data)
      if handle.aborted then return end
      for _, line in ipairs(data) do
        if line ~= "" then
          table.insert(handle.pending_chunks.stderr, line)
        end
      end
    end,
    on_exit = function(_, exit_code)
      vim.schedule(function()
        if handle.aborted then return end
        flush_chunks(handle)
        stop_timer(handle)

        local elapsed = string.format("%.1fs", (vim.uv.hrtime() - handle.start_time) / 1e9)

        -- Send completion to server
        client.send("stream/completed", {
          run = run,
          path = path,
          exit_code = exit_code,
          duration = elapsed,
        })

        -- Update winbar
        local icon = exit_code == 0 and "✓" or "✗"
        if vim.api.nvim_win_is_valid(handle.win) then
          vim.api.nvim_set_option_value("winbar",
            " sh: " .. command .. " " .. icon .. " exit " .. exit_code .. " (" .. elapsed .. ") ",
            { win = handle.win })
        end

        -- Toast
        local msg = command:sub(1, 40) .. " → exit " .. exit_code .. " (" .. elapsed .. ")"
        require("rummy.hud").show(icon .. " " .. msg)

        active_streams[path] = nil
      end)
    end,
  })

  -- Cleanup on buffer close
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      if not handle.aborted and handle.job_id then
        handle.aborted = true
        pcall(vim.fn.jobstop, handle.job_id)
        stop_timer(handle)

        local elapsed = string.format("%.1fs", (vim.uv.hrtime() - handle.start_time) / 1e9)
        client.send("stream/aborted", {
          run = run,
          path = path,
          reason = "buffer closed",
          duration = elapsed,
        })
      end
      active_streams[path] = nil
    end,
  })

  return handle
end

-- ── Internal helpers ────────────────────────────────────────────────

function flush_chunks(handle)
  if handle.aborted then return end
  if not vim.api.nvim_buf_is_valid(handle.buf) then return end

  local lines = {}
  local highlights = {}

  -- Interleave stdout and stderr in arrival order
  for _, line in ipairs(handle.pending_chunks.stdout) do
    table.insert(lines, "1│ " .. line)
  end
  for _, line in ipairs(handle.pending_chunks.stderr) do
    table.insert(lines, "2│ " .. line)
    table.insert(highlights, #lines) -- 1-indexed line number in this batch
  end

  if #lines == 0 then return end

  -- Send chunks to server
  local stdout_text = table.concat(handle.pending_chunks.stdout, "\n")
  local stderr_text = table.concat(handle.pending_chunks.stderr, "\n")
  if stdout_text ~= "" then
    client.send("stream", { run = handle.run, path = handle.path, channel = 1, chunk = stdout_text })
  end
  if stderr_text ~= "" then
    client.send("stream", { run = handle.run, path = handle.path, channel = 2, chunk = stderr_text })
  end

  handle.pending_chunks.stdout = {}
  handle.pending_chunks.stderr = {}

  -- Append to buffer
  local at_bottom = true
  if vim.api.nvim_win_is_valid(handle.win) then
    local top = vim.fn.line("w0", handle.win)
    local height = vim.api.nvim_win_get_height(handle.win)
    local total = vim.api.nvim_buf_line_count(handle.buf)
    at_bottom = (top + height - 1) >= (total - 3)
  end

  vim.api.nvim_set_option_value("modifiable", true, { buf = handle.buf })
  local total = vim.api.nvim_buf_line_count(handle.buf)
  if total == 1 and vim.api.nvim_buf_get_lines(handle.buf, 0, 1, false)[1] == "" then
    vim.api.nvim_buf_set_lines(handle.buf, 0, -1, false, lines)
  else
    vim.api.nvim_buf_set_lines(handle.buf, -1, -1, false, lines)
  end
  vim.api.nvim_set_option_value("modifiable", false, { buf = handle.buf })

  -- Highlight stderr lines in red
  local buf_total = vim.api.nvim_buf_line_count(handle.buf)
  local batch_start = buf_total - #lines
  for _, rel_idx in ipairs(highlights) do
    local abs_line = batch_start + rel_idx - 1
    if abs_line >= 0 then
      pcall(vim.api.nvim_buf_add_highlight, handle.buf, ns_id, "DiagnosticError", abs_line, 0, -1)
    end
  end

  -- Auto-scroll
  if at_bottom and vim.api.nvim_win_is_valid(handle.win) then
    pcall(vim.api.nvim_win_set_cursor, handle.win, { vim.api.nvim_buf_line_count(handle.buf), 0 })
  end
end

function stop_timer(handle)
  if handle.timer then
    handle.timer:stop()
    handle.timer:close()
    handle.timer = nil
  end
end

-- ── Public helpers ──────────────────────────────────────────────────

M.abort = function(path)
  local handle = active_streams[path]
  if not handle then return end
  handle.aborted = true
  if handle.job_id then pcall(vim.fn.jobstop, handle.job_id) end
  stop_timer(handle)

  local elapsed = string.format("%.1fs", (vim.uv.hrtime() - handle.start_time) / 1e9)
  client.send("stream/aborted", {
    run = handle.run,
    path = handle.path,
    reason = "user cancelled",
    duration = elapsed,
  })
  active_streams[path] = nil
end

M.abort_all = function()
  for path in pairs(active_streams) do
    M.abort(path)
  end
end

M.setup = function()
  vim.api.nvim_set_hl(0, "RummyStreamStderr", { fg = "#cc6666", default = true })
end

return M
