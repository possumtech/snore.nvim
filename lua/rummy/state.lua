-- Pure state container. No side effects, no requires of rummy modules.

local M = {}

local project_path = nil
local current_run = nil
local available_models = {}
local selected_model = nil
local interacted = false
local persona_name = nil

-- Per-run state buckets. Keyed by run alias.
local run_states = {}

local function ensure_run(alias)
  if not alias then return nil end
  if not run_states[alias] then
    run_states[alias] = {
      model = nil,
      model_display = nil,
      status = nil,
      turn = nil,
      status_text = nil,
      tokens_in = 0,
      tokens_out = 0,
      turn_tokens = 0,
      cost = nil,
      context_effective = nil,
      context_max = nil,
    }
  end
  return run_states[alias]
end

-- Project
M.get_project_path = function() return project_path end
M.set_project_path = function(p) project_path = p end

M.is_project_file = function(path)
  if not project_path then return false end
  local abs_path = vim.fn.fnamemodify(path, ":p")
  return abs_path:sub(1, #project_path) == project_path
end

M.get_relative_path = function(path)
  if not project_path then return path end
  local abs = vim.fn.fnamemodify(path, ":p")
  if abs:sub(1, #project_path) ~= project_path then return path end
  local rel = abs:sub(#project_path + 1)
  if rel:sub(1, 1) == "/" or rel:sub(1, 1) == "\\" then rel = rel:sub(2) end
  return rel
end

-- Model (global — available models are not per-run)
M.get_available_models = function() return available_models end
M.set_available_models = function(m) available_models = m end
M.get_selected_model = function() return selected_model end
M.set_selected_model = function(model) selected_model = model end
M.consume_selected_model = function()
  local m = selected_model
  selected_model = nil
  return m
end

-- Run identity
M.get_current_run = function() return current_run end
M.set_current_run = function(rid) current_run = rid end

-- Per-run state access
M.get_run_state = function(alias) return ensure_run(alias) end

M.get_model_display = function(alias)
  local a = alias or current_run
  if not a then return "Rummy" end
  local rs = run_states[a]
  return (rs and rs.model_display) or a
end
M.set_model_display = function(alias, d)
  local rs = ensure_run(alias)
  if rs then rs.model_display = d end
end

M.get_run_model = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.model
end
M.set_run_model = function(alias, m)
  local rs = ensure_run(alias)
  if rs then rs.model = m end
end

M.get_run_status = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.status
end
M.set_run_status = function(alias, s)
  local rs = ensure_run(alias)
  if rs then rs.status = s end
end

M.get_run_turn = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.turn
end
M.set_run_turn = function(alias, t)
  local rs = ensure_run(alias)
  if rs then rs.turn = t end
end

M.get_run_status_text = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.status_text
end
M.set_run_status_text = function(alias, t)
  local rs = ensure_run(alias)
  if rs then rs.status_text = t end
end

M.get_run_tokens = function(alias)
  local rs = run_states[alias or current_run]
  if not rs then return 0, 0 end
  return rs.tokens_in, rs.tokens_out
end
M.set_run_tokens = function(alias, i, o)
  local rs = ensure_run(alias)
  if rs then rs.tokens_in = i; rs.tokens_out = o end
end

M.get_turn_tokens = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.turn_tokens or 0
end
M.set_turn_tokens = function(alias, t)
  local rs = ensure_run(alias)
  if rs then rs.turn_tokens = t end
end

M.get_run_cost = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.cost
end
M.set_run_cost = function(alias, c)
  local rs = ensure_run(alias)
  if rs then rs.cost = c end
end

M.get_context_effective = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.context_effective
end
M.set_context_effective = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.context_effective = v end
end

M.get_context_max = function(alias)
  local rs = run_states[alias or current_run]
  return rs and rs.context_max
end
M.set_context_max = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.context_max = v end
end

M.rename_run = function(old_alias, new_alias)
  if run_states[old_alias] then
    run_states[new_alias] = run_states[old_alias]
    run_states[old_alias] = nil
  end
  if current_run == old_alias then current_run = new_alias end
end

-- Interaction
M.has_interacted = function() return interacted end
M.mark_interacted = function() interacted = true end

-- Persona
M.get_persona_name = function() return persona_name end
M.set_persona_name = function(name) persona_name = name end

return M
