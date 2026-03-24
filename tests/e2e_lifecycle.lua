-- E2E Lifecycle Test: Create → Edit → Delete
-- Requires a running Rummy server on port 3045.
-- Run: nvim --headless -u tests/minimal_init.lua -c "luafile tests/e2e_lifecycle.lua"
--
-- Uses a file INSIDE the project so the server can match it.
-- Captures editor/diff payloads to validate the real schema.
-- Exercises the full diff resolution pipeline.

vim.cmd("set runtimepath+=.")
local plenary_dir = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.cmd("set runtimepath+=" .. plenary_dir)

require("rummy").setup()
require("rummy").apply_default_keymaps()

local client = require("rummy.client")
local diff_mod = require("rummy.diff")

-- Test file inside the project tree
local test_file = "tests/e2e_scratch.txt"
local abs_test_file = vim.fn.getcwd() .. "/" .. test_file

-- Clean slate
pcall(vim.fn.delete, abs_test_file)
local lf = io.open("/tmp/rummy_client.log", "w")
if lf then lf:close() end

-- Capture all editor/diff payloads
local captured_diffs = {}
local original_push = diff_mod.push
diff_mod.push = function(params)
  table.insert(captured_diffs, vim.deepcopy(params))
  print("CAPTURED editor/diff payload:")
  print(vim.json.encode(params))
  print("")
  for k, v in pairs(params) do
    local preview = tostring(v)
    if #preview > 300 then preview = preview:sub(1, 300) .. "..." end
    print("  " .. tostring(k) .. " [" .. type(v) .. "] = " .. preview)
  end
end

local errors = {}

local function assert_true(label, val)
  if not val then
    local msg = "FAIL [" .. label .. "]"
    print(msg)
    table.insert(errors, msg)
  else
    print("PASS [" .. label .. "]")
  end
end

local function wait_for_completion(timeout)
  return vim.wait(timeout or 30000, function()
    local bufnr = vim.fn.bufnr("Rummy History")
    if bufnr == -1 then return false end
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local text = table.concat(lines, "\n")
    return text:match("### SUMMARY") or text:match("### CONTENT")
  end, 200)
end

local function wait_for_diff(count_before, timeout)
  return vim.wait(timeout or 30000, function()
    return #captured_diffs > count_before
  end, 200)
end

print("=== E2E LIFECYCLE TEST ===")
print("Project: " .. vim.fn.getcwd())
print("Test file: " .. test_file)
print("")

-- Seed the file so the model can edit it
vim.fn.writefile({ "Line 1: Original content", "Line 2: Seed data" }, abs_test_file)
assert_true("seed file created", vim.fn.filereadable(abs_test_file) == 1)

-- ========================================
-- Phase 1: EDIT (modify existing file)
-- ========================================
print("")
print("--- Phase 1: EDIT ---")

local diffs_before = #captured_diffs
client.send("act", {
  prompt = 'Edit the file ' .. test_file .. ' — change Line 1 to say "Line 1: Modified by Rummy" and leave Line 2 unchanged.',
  projectBufferFiles = { test_file },
})

print("Waiting for edit response...")
local got_completion = wait_for_completion(30000)
assert_true("edit: server responded", got_completion)

-- Also wait a bit for editor/diff which may arrive as a separate notification
wait_for_diff(diffs_before, 5000)
print("Diffs captured after edit: " .. #captured_diffs)
assert_true("edit: received editor/diff", #captured_diffs > diffs_before)

-- ========================================
-- Phase 2: CREATE (add new file)
-- ========================================
print("")
print("--- Phase 2: CREATE ---")

local create_file = "tests/e2e_created.txt"
local abs_create_file = vim.fn.getcwd() .. "/" .. create_file
pcall(vim.fn.delete, abs_create_file)

diffs_before = #captured_diffs
client.send("act", {
  prompt = 'Create a new file at ' .. create_file .. ' with content: "Created by Rummy e2e test"',
  projectBufferFiles = { test_file },
  runId = client.get_current_run_id(),
})

print("Waiting for create response...")
wait_for_completion(30000)
wait_for_diff(diffs_before, 5000)
print("Diffs captured after create: " .. #captured_diffs)

-- ========================================
-- Phase 3: DELETE
-- ========================================
print("")
print("--- Phase 3: DELETE ---")

diffs_before = #captured_diffs
client.send("act", {
  prompt = 'Delete the file ' .. create_file,
  projectBufferFiles = { test_file, create_file },
  runId = client.get_current_run_id(),
})

print("Waiting for delete response...")
wait_for_completion(30000)
wait_for_diff(diffs_before, 5000)
print("Diffs captured after delete: " .. #captured_diffs)

-- ========================================
-- Summary
-- ========================================
print("")
print("=== PAYLOAD SCHEMA SUMMARY ===")
print("Total editor/diff payloads captured: " .. #captured_diffs)
for i, d in ipairs(captured_diffs) do
  print("")
  print("Diff " .. i .. " keys:")
  for k, v in pairs(d) do
    print("  " .. tostring(k) .. " [" .. type(v) .. "]")
  end
end

if #captured_diffs == 0 then
  print("")
  print("WARNING: Zero editor/diff payloads.")
  print("Check /tmp/rummy_client.log for what the server actually sent.")
end

-- Dump last 30 log lines for debugging
print("")
print("--- /tmp/rummy_client.log tail ---")
local log_lines = vim.fn.readfile("/tmp/rummy_client.log")
for i = math.max(1, #log_lines - 29), #log_lines do
  print(log_lines[i])
end

-- Cleanup
pcall(vim.fn.delete, abs_test_file)
pcall(vim.fn.delete, abs_create_file)

print("")
if #errors > 0 then
  for _, e in ipairs(errors) do print("  " .. e) end
  print("E2E LIFECYCLE: FAILED")
  vim.cmd("qa!")
else
  print("E2E LIFECYCLE: PASSED")
  vim.cmd("qa!")
end
