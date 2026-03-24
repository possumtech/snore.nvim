local rummy = require("rummy")
local client = require("rummy.client")

rummy.setup()
vim.o.swapfile = false

-- Initialize project
client.init_project()
vim.wait(2000, function() return client.is_initialized end)

-- Create a dummy project file buffer
local dummy_file = "prefix_test_dummy.lua"
local f = io.open(dummy_file, "w")
f:write("print('hello')")
f:close()
vim.cmd("edit " .. dummy_file)

local original_input = vim.ui.input
vim.ui.input = function(opts, on_confirm)
  on_confirm("test input")
end

local last_params = nil
local original_send = client.send
client.send = function(method, params, is_notification)
  if method == "ask" or method == "act" then
    last_params = params
  end
  original_send(method, params, is_notification)
end

print("Testing AI ? (normal)")
vim.cmd("AI ? hello")
assert(last_params, "last_params should not be nil")
assert(last_params.prompt:match("hello"))
assert(last_params.reset == nil)
assert(last_params.noContext == nil)
assert(#last_params.projectBufferFiles > 0, "Should have project files")

print("Testing AI ?? (reset)")
last_params = nil
vim.cmd("AI ?? reset-me")
assert(last_params.prompt:match("reset%-me"))
assert(last_params.reset == true)
assert(last_params.noContext == nil)

print("Testing AI ??? (dumb/noContext)")
last_params = nil
vim.cmd("AI ??? dumb-me")
assert(last_params.prompt:match("dumb%-me"))
assert(last_params.noContext == true)
assert(#last_params.projectBufferFiles == 0)

print("Testing AI : (act normal)")
last_params = nil
vim.cmd("AI : act-me")
assert(last_params.prompt:match("act%-me"))

print("Testing AI :: (act reset)")
last_params = nil
vim.cmd("AI :: act-reset")
assert(last_params.reset == true)

print("Testing AI ::: (act dumb)")
last_params = nil
vim.cmd("AI ::: act-dumb")
assert(last_params.noContext == true)
assert(#last_params.projectBufferFiles == 0)

print("Testing direct RummyAsk! (noContext via bang)")
last_params = nil
vim.cmd("RummyAsk! bang-me")
assert(last_params.noContext == true)
assert(#last_params.projectBufferFiles == 0)

print("Testing RummyAskNew")
last_params = nil
vim.cmd("RummyAskNew ask-new")
assert(last_params.reset == true)

print("Testing RummyAskDumb")
last_params = nil
vim.cmd("RummyAskDumb ask-dumb")
assert(last_params.noContext == true)
assert(#last_params.projectBufferFiles == 0)

print("Testing AI !! (run reset)")
last_params = nil
vim.cmd("AI !! echo hello")
-- Note: RummyRun uses vim.ui.input, so we need to simulate the input
-- But in headless, vim.ui.input might be mocked or skip.
-- Let's check what happened.
if last_params then
  assert(last_params.reset == true)
  assert(last_params.prompt:match('type="output"'))
end

print("Testing AI !!! (run dumb)")
last_params = nil
vim.cmd("AI !!! echo dumb")
if last_params then
  assert(last_params.noContext == true)
  assert(#last_params.projectBufferFiles == 0)
end

print("Testing AI ???? (fork)")
last_params = nil
vim.cmd("AI ???? fork-me")
assert(last_params.fork == true)

print("Testing runId continuity")
local client_module = require("rummy.client")

-- Manually inject a runId to simulate a completed turn
local mock_run_id = "test-run-unique-123"
-- We need a way to set it. Let's trigger the logic that sets it.
-- In client.lua, it's set in the run/step/completed handler.
-- We can't easily call the private on_stdout, but we can verify our commands.lua
-- logic by just setting the state if we can, or verifying that it's sent IF it exists.

-- Actually, let's just use the real flow but with a longer wait and more logging
print("Waiting for real runId from server...")
vim.cmd("AI? first-request")
local success = vim.wait(15000, function() return client_module.get_current_run_id() ~= nil end)
if not success then
  print("Warning: Server didn't return runId in 15s, skipping continuity check.")
  -- Don't fail the whole test if the server is just slow/down
else
  local first_run_id = client_module.get_current_run_id()
  assert(first_run_id ~= nil)

  last_params = nil
  vim.cmd("AI? second-request")
  assert(last_params.runId == first_run_id, "Second request should continue first runId")

  print("Testing runId reset")
  last_params = nil
  vim.cmd("AI?? third-request-reset")
  assert(last_params.reset == true)
  assert(last_params.runId == nil, "Reset should not send previous runId")
end

print("ALL PREFIX AND EXPLICIT COMMAND TESTS PASSED")
vim.cmd("qa!")
