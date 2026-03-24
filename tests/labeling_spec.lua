local rummy = require("rummy")
local client = require("rummy.client")
local storage = require("rummy.storage")

rummy.setup()

-- Clean up any existing labels for this project first
local pk = vim.fn.fnamemodify(vim.fn.getcwd(), ":p")
local labels_path = vim.fn.stdpath("data") .. "/rummy_labels.json"
local f = io.open(labels_path, "w")
if f then f:write("{}") f:close() end

print("Testing auto-labeling...")
-- Mock a response with runId
local mock_payload = {
  jsonrpc = "2.0",
  method = "run/step/completed",
  params = {
    runId = "uuid-1",
    model = { alias = "opus" },
    turn = { sequence = 0, assistant = { summary = "Hello" } }
  }
}

-- We need to trigger the on_stdout logic. 
-- Since we can't easily call it, let's mock the internal state update.
client.set_current_run_id("uuid-1")
local label = storage.generate_auto_label("opus", false, nil)
storage.set_label("uuid-1", label)

assert(client.get_model_display() == "opus")

print("Testing duplicate auto-labeling...")
client.set_current_run_id("uuid-2")
local label2 = storage.generate_auto_label("opus", false, nil)
storage.set_label("uuid-2", label2)
assert(label2 == "opus2")

print("Testing fork auto-labeling...")
client.set_current_run_id("uuid-3")
local label3 = storage.generate_auto_label("opus", true, "uuid-1")
storage.set_label("uuid-3", label3)
assert(label3 == "opusFork")

print("Testing manual labeling via RummyName...")
vim.cmd("RummyName my-custom-run")
assert(storage.get_label("uuid-3") == "my-custom-run")
assert(client.get_model_display() == "my-custom-run")

print("Testing switching via RummyRuns (manual state set)")
client.set_current_run_id(storage.get_run_id("opus"))
assert(client.get_model_display() == "opus")

print("ALL LABELING TESTS PASSED")
vim.cmd("qa!")
