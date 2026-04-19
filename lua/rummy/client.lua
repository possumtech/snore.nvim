-- Thin facade over state, transport, and dispatch.
-- Re-exports the public API so existing code continues to require("rummy.client").

local M = {}
local state = require("rummy.state")
local transport = require("rummy.transport")

-- ── Re-export state ─────────────────────────────────────────────────

-- No current_run facade — buffer-per-run means the caller always
-- knows (or resolves) the alias explicitly. A command in a run tab
-- reads run_tab.current_alias(); in a source buffer reads vim.b.rummy_run;
-- in an input buffer parses the alias from the buffer name. Commands
-- invoked outside any of those contexts refuse, not fall back.
M.get_model_display = state.get_model_display
M.set_model_display = state.set_model_display
M.get_available_models = state.get_available_models
M.set_selected_model = state.set_selected_model
M.consume_selected_model = state.consume_selected_model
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
M.set_context_effective = state.set_context_effective
M.get_context_max = state.get_context_max
M.set_context_max = state.set_context_max
M.is_project_file = state.is_project_file
M.get_relative_path = state.get_relative_path
M.rename_run = state.rename_run

-- ── Re-export transport ─────────────────────────────────────────────

M.send = transport.send
M.send_async = transport.send_async
M.stop = transport.stop
M.init_project = transport.init_project
M.flush_queue = transport.flush_queue

-- ── Client-level actions ────────────────────────────────────────────

-- A notification that knows which run it's about; caller passes the
-- alias so the display prefix is that run's model (not a global).
M.notify = function(msg, level, run)
  state.mark_interacted()
  local prefix = state.get_model_display(run)
  vim.notify(prefix .. ": " .. msg, level or vim.log.levels.INFO)
  require("rummy.statusline").mark_dirty()
  vim.cmd("redrawstatus")
end

-- 2.0.0: run config (temperature, contextLimit, model, persona) is a
-- body-less `set` on the run:// entry with the change in attributes.
-- All helpers below require an explicit run alias; refuse otherwise.
local function set_run_attrs(run, attrs)
  M.send("set", { path = "run://" .. run, attributes = attrs })
end

M.set_temperature = function(t, run)
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  set_run_attrs(run, { temperature = t })
end

M.context_down = function(run)
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  local eff = state.get_context_effective(run)
  if not eff then M.notify("No context size known yet", vim.log.levels.WARN, run); return end
  local new_limit = math.floor(eff * 0.9)
  state.set_context_effective(run, new_limit)
  set_run_attrs(run, { contextLimit = new_limit })
  M.notify("Context: " .. new_limit .. " tokens", nil, run)
end

M.context_up = function(run)
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  local eff = state.get_context_effective(run)
  if not eff then M.notify("No context size known yet", vim.log.levels.WARN, run); return end
  local new_limit = math.floor(eff * 1.1)
  state.set_context_effective(run, new_limit)
  set_run_attrs(run, { contextLimit = new_limit })
  M.notify("Context: " .. new_limit .. " tokens", nil, run)
end

M.context_reset = function(run)
  if not run then M.notify("No active run", vim.log.levels.WARN); return end
  state.set_context_effective(run, nil)
  set_run_attrs(run, { contextLimit = vim.NIL })
  M.notify("Context: reset to model default", nil, run)
end

M.query_skills = function(callback, run)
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
-- On BufEnter we want the HUD to reflect the project-level constraint
-- overlay (active / read_only / ignore / unconstrained). Constraints
-- are project-scoped, so getConstraints returns the entire overlay in
-- one call and we pattern-match client-side. getEntries would only
-- give us per-run fidelity, which isn't the right signal for this HUD.
vim.api.nvim_create_autocmd("BufEnter", {
  group = augroup,
  callback = function()
    if not state.has_interacted() then return end
    local name = vim.api.nvim_buf_get_name(0)
    if name == "" or not state.is_project_file(name) then return end
    local stat = vim.loop.fs_stat(name)
    if not stat or stat.type ~= "file" then return end
    local hud = require("rummy.hud")
    if hud.get_buffer_visibility() then return end

    local rel = state.get_relative_path(name)
    M.send("getConstraints", {}, false, function(rows)
      if type(rows) ~= "table" then return end
      local vis_map = { active = "active", readonly = "read_only", ignore = "ignored" }
      local buf = vim.fn.bufnr(name)
      if buf < 0 then return end
      -- Exact-match first; then prefix/glob (same pattern rules as server).
      for _, row in ipairs(rows) do
        if row.pattern == rel then
          local v = vis_map[row.visibility]
          if v then
            vim.schedule(function() hud.mark_buffer(v, buf) end)
            return
          end
        end
      end
    end)
  end,
})

-- ── Test hooks ──────────────────────────────────────────────────────

M._test_handle_notification = function(payload)
  require("rummy.dispatch").handle_notification(transport.normalize(payload))
end

return M
