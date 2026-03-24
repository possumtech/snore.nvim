-- Diff finding resolution engine.
--
-- Protocol:
--   1. editor/diff notifications arrive during a turn, one per proposed edit.
--      Payload: { findingId, type, file, patch }
--   2. Client applies the udiff patch to the filesystem, then sends run/resolve:
--      { runId, resolution: { category: "diff", id: findingId, action } }
--      action: "accepted" | "rejected" | "modified"
--   3. Run is paused at status "proposed" until all findings are resolved.
--   4. After last resolution, server auto-resumes the run.

local M = {}
local client = require("rummy.client")
local patch_mod = require("rummy.patch")

local pending = {}     -- array of finding objects from editor/diff
local current_idx = 0
local diff_buf = nil   -- scratch buffer for proposed content
local diff_win = nil   -- split window for proposed content
local yolo = false     -- auto-accept mode

local function log(msg)
  local f = io.open("/tmp/rummy_client.log", "a")
  if f then
    f:write(os.date("%Y-%m-%d %H:%M:%S ") .. "DIFF: " .. msg .. "\n")
    f:flush()
    f:close()
  end
end

local function cleanup()
  if diff_win and vim.api.nvim_win_is_valid(diff_win) then
    vim.api.nvim_win_close(diff_win, true)
  end
  if diff_buf and vim.api.nvim_buf_is_valid(diff_buf) then
    vim.api.nvim_buf_delete(diff_buf, { force = true })
  end
  diff_win = nil
  diff_buf = nil
end

local function resolve(finding, action)
  local run_id = finding.runId or client.get_current_run_id()
  local resolution = {
    category = "diff",
    id = finding.findingId,
    action = action,
  }
  log("RESOLVE: findingId=" .. tostring(finding.findingId) .. " action=" .. action)
  client.send("run/resolve", { runId = run_id, resolution = resolution })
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
    vim.notify("Rummy: Patch failed for " .. file_path .. ": " .. tostring(err), vim.log.levels.ERROR)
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
    -- Show raw patch if application fails
    proposed_lines = vim.split(finding.patch, "\n")
    vim.notify("Rummy: Patch preview failed: " .. tostring(err), vim.log.levels.WARN)
  end

  -- Open original file
  if vim.fn.filereadable(abs_path) == 1 then
    vim.cmd("edit " .. vim.fn.fnameescape(abs_path))
  else
    vim.cmd("enew")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {})
    vim.api.nvim_buf_set_name(0, abs_path)
  end
  vim.cmd("diffthis")

  -- Create scratch buffer with proposed content
  diff_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(diff_buf, 0, -1, false, proposed_lines)
  vim.api.nvim_buf_set_name(diff_buf, "rummy://proposed/" .. vim.fn.fnamemodify(file_path, ":t"))
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = diff_buf })
  vim.api.nvim_set_option_value("modifiable", false, { buf = diff_buf })
  vim.api.nvim_set_option_value("filetype", vim.filetype.match({ filename = file_path }) or "", { buf = diff_buf })

  -- Vertical split with proposed
  vim.cmd("vertical rightbelow sbuffer " .. diff_buf)
  diff_win = vim.api.nvim_get_current_win()
  vim.cmd("diffthis")

  -- Back to original
  vim.cmd("wincmd p")

  vim.notify(string.format(
    "Rummy: Diff %d/%d — %s [<leader>ay accept, <leader>an reject]",
    current_idx, #pending, file_path
  ))
end

local function advance()
  if current_idx < #pending then
    current_idx = current_idx + 1
    show_current()
  else
    cleanup()
    pending = {}
    current_idx = 0
    vim.notify("Rummy: All findings resolved")
  end
end

-- Called by client.lua when editor/diff notification arrives.
M.push = function(params)
  local finding = {
    findingId = params.findingId or params.id,
    type = params.type or "diff",
    file = params.file or params.path,
    patch = params.patch,
    runId = params.runId,
  }
  log("PUSH: findingId=" .. tostring(finding.findingId) .. " file=" .. tostring(finding.file))
  table.insert(pending, finding)

  if yolo then
    -- Auto-apply and resolve immediately
    local ok = apply_patch_to_file(finding)
    resolve(finding, ok and "accepted" or "rejected")
    vim.notify("Rummy [yolo]: " .. (ok and "Applied" or "Failed") .. " " .. tostring(finding.file))
    return
  end

  if current_idx == 0 then
    current_idx = 1
    vim.schedule(function() show_current() end)
  else
    vim.notify(string.format("Rummy: Queued finding (%d pending)", #pending - current_idx + 1))
  end
end

M.accept = function()
  if current_idx < 1 or current_idx > #pending then
    vim.notify("Rummy: No pending finding", vim.log.levels.WARN)
    return
  end
  local finding = pending[current_idx]
  local ok = apply_patch_to_file(finding)
  resolve(finding, ok and "accepted" or "rejected")
  cleanup()
  advance()
end

M.reject = function()
  if current_idx < 1 or current_idx > #pending then
    vim.notify("Rummy: No pending finding", vim.log.levels.WARN)
    return
  end
  resolve(pending[current_idx], "rejected")
  cleanup()
  advance()
end

M.abort = function()
  local run_id = client.get_current_run_id()
  if run_id then
    client.send("run/abort", { runId = run_id })
  end
  cleanup()
  pending = {}
  current_idx = 0
  vim.notify("Rummy: Run aborted, all findings discarded")
end

M.next = function()
  if current_idx < #pending then
    current_idx = current_idx + 1
    show_current()
  else
    vim.notify("Rummy: No more findings", vim.log.levels.INFO)
  end
end

M.prev = function()
  if current_idx > 1 then
    current_idx = current_idx - 1
    show_current()
  else
    vim.notify("Rummy: At first finding", vim.log.levels.INFO)
  end
end

M.set_yolo = function(enabled)
  yolo = enabled
  vim.notify("Rummy: Yolo mode " .. (enabled and "ON" or "OFF"))
end

M.is_yolo = function() return yolo end
M.has_pending = function() return #pending > 0 end
M.pending_count = function() return #pending end

return M
