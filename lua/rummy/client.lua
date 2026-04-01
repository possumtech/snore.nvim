-- Thin facade over state, transport, and dispatch.
-- Re-exports the public API so existing code continues to require("rummy.client").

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
M.get_run_cost = state.get_run_cost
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
  vim.cmd("redrawstatus")
end

-- Temperature: server owns state
M.set_temperature = function(t)
  M.send("setTemperature", { temperature = t })
end

-- Context: client does percent math, server stores absolute limit
M.context_down = function()
  if not state.get_context_effective() then
    M.send("getContext", { model = state.get_model_display() }, false, function(result)
      state.set_context_effective(result.effective)
      if result.effective then
        M.send("setContextLimit", { limit = math.floor(result.effective * 0.9) })
      end
    end)
    return
  end
  M.send("setContextLimit", { limit = math.floor(state.get_context_effective() * 0.9) })
end

M.context_up = function()
  if not state.get_context_effective() then
    M.send("getContext", { model = state.get_model_display() }, false, function(result)
      state.set_context_effective(result.effective)
      if result.effective then
        M.send("setContextLimit", { limit = math.floor(result.effective * 1.1) })
      end
    end)
    return
  end
  M.send("setContextLimit", { limit = math.floor(state.get_context_effective() * 1.1) })
end

M.context_reset = function()
  state.set_context_effective(nil)
  M.send("setContextLimit", { limit = vim.NIL })
end

-- Skills: server owns state, client queries via callback
M.query_skills = function(callback)
  M.send("getSkills", {}, false, function(result)
    if type(result) == "table" and callback then
      callback(result)
    end
  end)
end

-- ── Buffer file list ────────────────────────────────────────────────

M.get_project_buffer_files = function()
  local project_path = state.get_project_path()
  if not project_path then return {} end
  local files = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      local name = vim.api.nvim_buf_get_name(buf)
      local stat = name ~= "" and vim.loop.fs_stat(name)
      if stat and stat.type == "file" then
        if not name:match("Rummy History$") and state.is_project_file(name) then
          table.insert(files, state.get_relative_path(name))
        end
      end
    end
  end
  return files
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
      M.send("fileStatus", { pattern = state.get_relative_path(name) })
    end
  end,
})

-- ── Test hooks ──────────────────────────────────────────────────────

M._test_handle_notification = function(payload)
  require("rummy.dispatch").handle_notification(transport.normalize(payload))
end
M._test_normalize = transport.normalize

return M
