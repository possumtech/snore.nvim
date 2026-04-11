-- Thin facade over state, transport, and dispatch.
-- Re-exports the public API so existing code continues to require("rummy.client").
-- Aligned with CLIENT.md v2 interface.

local M = {}
local state = require("rummy.state")
local transport = require("rummy.transport")

-- ── Re-export state ─────────────────────────────────────────────────

M.get_model_display = state.get_model_display
M.set_model_display = state.set_model_display
M.get_available_models = state.get_available_models
M.set_selected_model = state.set_selected_model
M.consume_selected_model = state.consume_selected_model
M.get_current_run = state.get_current_run
M.set_current_run = state.set_current_run
M.has_interacted = state.has_interacted
M.mark_interacted = state.mark_interacted
M.get_persona_name = state.get_persona_name
M.set_persona_name = state.set_persona_name
M.get_run_status = state.get_run_status
M.get_run_turn = state.get_run_turn
M.get_run_status_text = state.get_run_status_text
M.get_run_tokens = state.get_run_tokens
M.get_turn_tokens = state.get_turn_tokens
M.get_run_cost = state.get_run_cost
M.get_run_model = state.get_run_model
M.set_run_model = state.set_run_model
M.get_context_effective = state.get_context_effective
M.get_context_max = state.get_context_max
M.reset_run_stats = state.reset_run_stats
M.is_project_file = state.is_project_file
M.get_relative_path = state.get_relative_path

-- ── Re-export transport ─────────────────────────────────────────────

M.send = transport.send
M.send_async = transport.send_async
M.stop = transport.stop
M.init_project = transport.init_project
M.flush_queue = transport.flush_queue

-- ── Client-level actions ────────────────────────────────────────────

M.notify = function(msg, level)
  state.mark_interacted()
  vim.notify(state.get_model_display() .. ": " .. msg, level or vim.log.levels.INFO)
  require("rummy.statusline").mark_dirty()
  vim.cmd("redrawstatus")
end

-- Run config: temperature, contextLimit, persona, model — all via run/config
M.set_temperature = function(t)
  local run = state.get_current_run()
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  M.send("run/config", { run = run, temperature = t })
end

M.context_down = function()
  local eff = state.get_context_effective()
  if not eff then M.notify("No context size known yet", vim.log.levels.WARN); return end
  local run = state.get_current_run()
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  local new_limit = math.floor(eff * 0.9)
  state.set_context_effective(new_limit)
  M.send("run/config", { run = run, contextLimit = new_limit })
  M.notify("Context: " .. new_limit .. " tokens")
end

M.context_up = function()
  local eff = state.get_context_effective()
  if not eff then M.notify("No context size known yet", vim.log.levels.WARN); return end
  local run = state.get_current_run()
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  local new_limit = math.floor(eff * 1.1)
  state.set_context_effective(new_limit)
  M.send("run/config", { run = run, contextLimit = new_limit })
  M.notify("Context: " .. new_limit .. " tokens")
end

M.context_reset = function()
  local run = state.get_current_run()
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  state.set_context_effective(nil)
  M.send("run/config", { run = run, contextLimit = vim.NIL })
  M.notify("Context: reset to model default")
end

-- Skills: per-run, server loads from config dir
M.query_skills = function(callback)
  local run = state.get_current_run()
  if not run then
    if callback then callback({}) end
    return
  end
  M.send("getSkills", { run = run }, false, function(result)
    if type(result) == "table" and callback then
      callback(result)
    end
  end)
end

-- ── Autocmds ────────────────────────────────────────────────────────

local augroup = vim.api.nvim_create_augroup("Rummy", { clear = true })
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = augroup,
  callback = function() M.stop() end,
})
vim.api.nvim_create_autocmd("BufEnter", {
  group = augroup,
  callback = function()
    if not state.has_interacted() then return end
    local name = vim.api.nvim_buf_get_name(0)
    if name == "" or not state.is_project_file(name) then return end
    local stat = vim.loop.fs_stat(name)
    if not stat or stat.type ~= "file" then return end
    local hud = require("rummy.hud")
    if not hud.get_buffer_visibility() then
      M.send("getEntries", { pattern = state.get_relative_path(name) })
    end
  end,
})

-- ── Test hooks ──────────────────────────────────────────────────────

M._test_handle_notification = function(payload)
  require("rummy.dispatch").handle_notification(transport.normalize(payload))
end
M._test_normalize = transport.normalize

return M
