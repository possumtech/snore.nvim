-- Diff finding resolution engine.
--
-- Protocol:
--   1. editor/diff notifications arrive during a turn, one per proposed edit.
--      Payload: { findingId, type, file, patch }
--   2. Client applies the udiff patch to the filesystem, then sends run/resolve:
--      { run, resolution: { category: "diff", id: findingId, action } }
--      action: "accepted" | "rejected" | "modified"
--   3. Run is paused at status "proposed" until all findings are resolved.
--   4. After last resolution, server auto-resumes the run.

local M = {}
local client = require("rummy.client")
local patch_mod = require("rummy.patch")
local cfg = require("rummy.config")

local pending = {}     -- array of finding objects from editor/diff
local current_idx = 0
local orig_buf = nil   -- scratch buffer with disk content (left)
local diff_buf = nil   -- scratch buffer with proposed content (right)
local orig_win = nil   -- window showing original
local diff_win = nil   -- window showing proposed
local diff_tab = nil   -- dedicated tab for diff review
local yolo = false     -- auto-accept mode

local function log(msg)
  local f = io.open(cfg.get("log_path"), "a")
  if f then
    f:write(os.date("%Y-%m-%d %H:%M:%S ") .. "DIFF: " .. msg .. "\n")
    f:flush()
    f:close()
  end
end

local function cleanup()
  -- Close the diff tab — this closes both windows in it
  if diff_tab then
    pcall(vim.cmd, "tabclose " .. vim.api.nvim_tabpage_get_number(diff_tab))
  end
  -- Delete scratch buffers
  if orig_buf and vim.api.nvim_buf_is_valid(orig_buf) then
    vim.api.nvim_buf_delete(orig_buf, { force = true })
  end
  if diff_buf and vim.api.nvim_buf_is_valid(diff_buf) then
    vim.api.nvim_buf_delete(diff_buf, { force = true })
  end
  orig_buf = nil
  diff_buf = nil
  orig_win = nil
  diff_win = nil
  diff_tab = nil
end

local function resolve(finding, action)
  local run_id = finding.run or client.get_current_run()
  local resolution = {
    category = "diff",
    id = finding.findingId,
    action = action,
  }
  log("RESOLVE: findingId=" .. tostring(finding.findingId) .. " action=" .. action)
  client.send("run/resolve", { run = run_id, resolution = resolution })
end

local function apply_patch_to_file(finding)
  local file_path = finding.file
  local abs_path = vim.fn.fnamemodify(file_path, ":p")
  local patch_text = finding.patch

  -- Read original content
  local original = ""
  if vim.fn.filereadable(abs_path) == 1 then
    local lines = vim.fn.readfile(abs_path)
    original = table.concat(lines, "\n") .. "\n"
  end

  -- Apply patch
  local new_content, err = patch_mod.apply_patch(original, patch_text)
  if not new_content then
    log("PATCH FAILED: " .. tostring(err))
    require("rummy.client").notify("Patch failed for " .. file_path .. ": " .. tostring(err), vim.log.levels.ERROR)
    return false
  end

  -- Write to file
  local new_lines = vim.split(new_content, "\n")
  if #new_lines > 0 and new_lines[#new_lines] == "" then
    table.remove(new_lines)
  end

  -- Ensure parent directory exists
  local dir = vim.fn.fnamemodify(abs_path, ":h")
  vim.fn.mkdir(dir, "p")

  vim.fn.writefile(new_lines, abs_path)

  -- Reload buffer if open
  local bufnr = vim.fn.bufnr(abs_path)
  if bufnr ~= -1 then
    vim.api.nvim_buf_call(bufnr, function()
      vim.cmd("edit!")
    end)
  end

  log("APPLIED: " .. file_path)
  return true
end

local function show_current()
  cleanup()
  if current_idx < 1 or current_idx > #pending then return end
  local finding = pending[current_idx]
  local file_path = finding.file
  local abs_path = vim.fn.fnamemodify(file_path, ":p")

  -- Read original content
  local original_lines = {}
  if vim.fn.filereadable(abs_path) == 1 then
    original_lines = vim.fn.readfile(abs_path)
  end

  -- Compute proposed content by applying patch
  local original_content = table.concat(original_lines, "\n") .. "\n"
  local new_content, err = patch_mod.apply_patch(original_content, finding.patch)
  local proposed_lines
  if new_content then
    proposed_lines = vim.split(new_content, "\n")
    if #proposed_lines > 0 and proposed_lines[#proposed_lines] == "" then
      table.remove(proposed_lines)
    end
  else
    proposed_lines = vim.split(finding.patch, "\n")
    require("rummy.client").notify("Patch preview failed: " .. tostring(err), vim.log.levels.WARN)
  end

  local ft = vim.filetype.match({ filename = file_path }) or ""

  -- Dedicated diff tab — isolated from the user's layout and the modal
  vim.cmd("tabnew")
  diff_tab = vim.api.nvim_get_current_tabpage()

  -- Left: editable scratch buffer. For existing files: disk content. For new files: proposed content.
  -- New files get pre-populated so the user starts with the proposal and can edit before \ae.
  local left_lines = original_lines
  if #left_lines == 0 then left_lines = proposed_lines end
  orig_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(orig_buf, 0, -1, false, left_lines)
  vim.api.nvim_buf_set_name(orig_buf, "rummy://original/" .. vim.fn.fnamemodify(file_path, ":t"))
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = orig_buf })
  vim.api.nvim_set_option_value("filetype", ft, { buf = orig_buf })
  vim.api.nvim_win_set_buf(0, orig_buf)
  orig_win = vim.api.nvim_get_current_win()
  vim.cmd("diffthis")

  -- Right: scratch buffer with proposed content (read-only reference)
  diff_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(diff_buf, 0, -1, false, proposed_lines)
  vim.api.nvim_buf_set_name(diff_buf, "rummy://proposed/" .. vim.fn.fnamemodify(file_path, ":t"))
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = diff_buf })
  vim.api.nvim_set_option_value("modifiable", false, { buf = diff_buf })
  vim.api.nvim_set_option_value("filetype", ft, { buf = diff_buf })

  vim.cmd("vertical rightbelow sbuffer " .. diff_buf)
  diff_win = vim.api.nvim_get_current_win()
  vim.cmd("diffthis")

  -- Focus the original (left) — that's where the user works
  vim.api.nvim_set_current_win(orig_win)

  -- Winbar shows persistent diff info instead of a disappearing notification
  local winbar = string.format(
    " Diff %d/%d — %s  │  do/dp  ]c/[c  \\ay=accept  \\ae=edited  \\an=reject",
    current_idx, #pending, file_path
  )
  vim.api.nvim_set_option_value("winbar", winbar, { win = orig_win })
  vim.api.nvim_set_option_value("winbar", winbar, { win = diff_win })
end

local function advance()
  if current_idx < #pending then
    current_idx = current_idx + 1
    show_current()
  else
    cleanup()
    pending = {}
    current_idx = 0
    require("rummy.client").notify("All findings resolved", vim.log.levels.INFO)
  end
end

-- Called by client.lua when editor/diff notification arrives.
M.push = function(params)
  local finding = {
    findingId = params.findingId or params.id,
    type = params.type or "diff",
    file = params.file or params.path,
    patch = params.patch,
    run = params.run,
  }
  log("PUSH: findingId=" .. tostring(finding.findingId) .. " file=" .. tostring(finding.file))

  -- Reject findings with no usable patch (error, warning, or null patch)
  -- Reject findings with no usable patch (normalized: vim.NIL already → nil)
  if not finding.patch then
    local reason = params.error or params.warning or "no patch"
    log("FINDING REJECTED: " .. tostring(reason))
    local display = require("rummy.client").get_model_display()
    vim.api.nvim_echo({{ display .. ": edit rejected — " .. tostring(finding.file), "WarningMsg" }}, false, {})
    resolve(finding, "rejected")
    return
  end

  table.insert(pending, finding)

  if yolo then
    -- Auto-apply and resolve immediately
    local ok = apply_patch_to_file(finding)
    resolve(finding, ok and "accepted" or "rejected")
    require("rummy.client").notify("[yolo] " .. (ok and "Applied" or "Failed") .. " " .. tostring(finding.file))
    return
  end

  if current_idx == 0 then
    current_idx = 1
    vim.schedule(function() show_current() end)
  else
    require("rummy.client").notify(string.format("Queued finding (%d pending)", #pending - current_idx + 1))
  end
end

local function write_finding(finding, source_buf)
  local abs_path = vim.fn.fnamemodify(finding.file, ":p")
  vim.fn.mkdir(vim.fn.fnamemodify(abs_path, ":h"), "p")
  local lines = vim.api.nvim_buf_get_lines(source_buf, 0, -1, false)
  vim.fn.writefile(lines, abs_path)
  local user_buf = vim.fn.bufnr(abs_path)
  if user_buf ~= -1 then
    vim.api.nvim_buf_call(user_buf, function() vim.cmd("edit!") end)
  end
end

-- \ay — accept the proposal exactly as the model proposed it
M.accept = function()
  if current_idx < 1 or current_idx > #pending then
    require("rummy.client").notify("No pending finding", vim.log.levels.WARN)
    return
  end
  local finding = pending[current_idx]

  if diff_buf and vim.api.nvim_buf_is_valid(diff_buf) then
    write_finding(finding, diff_buf)
    log("ACCEPTED (proposal): " .. finding.file)
    resolve(finding, "accepted")
  else
    local ok = apply_patch_to_file(finding)
    resolve(finding, ok and "accepted" or "rejected")
  end

  cleanup()
  advance()
end

-- \ae — accept my edits (the left buffer, after do/dp modifications)
M.accept_edits = function()
  if current_idx < 1 or current_idx > #pending then
    require("rummy.client").notify("No pending finding", vim.log.levels.WARN)
    return
  end
  local finding = pending[current_idx]

  if orig_buf and vim.api.nvim_buf_is_valid(orig_buf) then
    write_finding(finding, orig_buf)
    log("ACCEPTED (edited): " .. finding.file)
    resolve(finding, "accepted")
  else
    local ok = apply_patch_to_file(finding)
    resolve(finding, ok and "accepted" or "rejected")
  end

  cleanup()
  advance()
end

M.reject = function()
  if current_idx < 1 or current_idx > #pending then
    require("rummy.client").notify("No pending finding", vim.log.levels.WARN)
    return
  end
  -- Scratch buffers are throwaway — just close and resolve
  resolve(pending[current_idx], "rejected")
  cleanup()
  advance()
end

M.abort = function()
  local run_id = client.get_current_run()
  if run_id then
    client.send("run/abort", { run = run_id })
  end
  cleanup()
  pending = {}
  current_idx = 0
  require("rummy.client").notify("Run aborted, all findings discarded", vim.log.levels.INFO)
end

M.next = function()
  if current_idx < #pending then
    current_idx = current_idx + 1
    show_current()
  else
    require("rummy.client").notify("No more findings", vim.log.levels.INFO)
  end
end

M.prev = function()
  if current_idx > 1 then
    current_idx = current_idx - 1
    show_current()
  else
    require("rummy.client").notify("At first finding", vim.log.levels.INFO)
  end
end

M.set_yolo = function(enabled)
  yolo = enabled
  require("rummy.client").notify("Yolo mode " .. (enabled and "ON" or "OFF"), vim.log.levels.INFO)
end

M.is_yolo = function() return yolo end
M.pending_count = function() return #pending end

return M
