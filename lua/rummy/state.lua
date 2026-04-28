-- Pure state container. No side effects, no requires of rummy modules.
-- Every accessor requires an explicit run alias.

local M = {}

local project_path = nil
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
      budget_ceiling = nil,
      budget_usage = nil,
      budget_free = nil,
      last_seen_id = 0,
      pending_proposals = {},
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

-- Per-run state access — every accessor requires explicit alias.
M.get_run_state = function(alias) return ensure_run(alias) end

M.get_model_display = function(alias)
  if not alias then return "Rummy" end
  local rs = run_states[alias]
  return (rs and rs.model_display) or alias
end
M.set_model_display = function(alias, d)
  local rs = ensure_run(alias)
  if rs then rs.model_display = d end
end

M.get_run_model = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.model
end
M.set_run_model = function(alias, m)
  local rs = ensure_run(alias)
  if rs then rs.model = m end
end

M.get_run_status = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.status
end
M.set_run_status = function(alias, s)
  local rs = ensure_run(alias)
  if rs then rs.status = s end
end

M.get_run_turn = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.turn
end
M.set_run_turn = function(alias, t)
  local rs = ensure_run(alias)
  if rs then rs.turn = t end
end

M.get_run_status_text = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.status_text
end
M.set_run_status_text = function(alias, t)
  local rs = ensure_run(alias)
  if rs then rs.status_text = t end
end

M.get_run_tokens = function(alias)
  local rs = alias and run_states[alias]
  if not rs then return 0, 0 end
  return rs.tokens_in, rs.tokens_out
end
M.set_run_tokens = function(alias, i, o)
  local rs = ensure_run(alias)
  if rs then rs.tokens_in = i; rs.tokens_out = o end
end

M.get_turn_tokens = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.turn_tokens or 0
end
M.set_turn_tokens = function(alias, t)
  local rs = ensure_run(alias)
  if rs then rs.turn_tokens = t end
end

M.get_run_cost = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.cost
end
M.set_run_cost = function(alias, c)
  local rs = ensure_run(alias)
  if rs then rs.cost = c end
end

M.get_context_effective = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.context_effective
end
M.set_context_effective = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.context_effective = v end
end

M.get_context_max = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.context_max
end
M.set_context_max = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.context_max = v end
end

M.get_budget_ceiling = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.budget_ceiling
end
M.set_budget_ceiling = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.budget_ceiling = v end
end

M.get_budget_usage = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.budget_usage
end
M.set_budget_usage = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.budget_usage = v end
end

M.get_budget_free = function(alias)
  local rs = alias and run_states[alias]
  return rs and rs.budget_free
end
M.set_budget_free = function(alias, v)
  local rs = ensure_run(alias)
  if rs then rs.budget_free = v end
end

-- Status glyph keyed off the integer status code class. Authoritative
-- signal under v2: terminal statuses are {200,204,413,422,499,500};
-- 1xx is in-flight. 499 carves out from 4xx (cancellation reads
-- differently from a fault). A 1xx run with unresolved proposals
-- shows '?' — the run is parked waiting on the user, not working.
M.run_glyph = function(alias)
  local status = M.get_run_status(alias)
  if status == nil then return "·" end
  if type(status) == "string" then
    return ({ disconnected = "✗" })[status] or "?"
  end
  if status >= 100 and status < 200 then
    if M.pending_proposal_count(alias) > 0 then return "?" end
    return "◉"
  end
  if status >= 200 and status < 300 then return "✓" end
  if status == 499 then return "⊘" end
  if status >= 400 and status < 500 then return "⚠" end
  if status >= 500 then return "✗" end
  return "?"
end

-- Entry cursor (highest entry.id seen for the run). Monotone advance only.
M.get_since = function(alias)
  local rs = alias and run_states[alias]
  return (rs and rs.last_seen_id) or 0
end
M.advance_since = function(alias, id)
  if type(id) ~= "number" then return end
  local rs = ensure_run(alias)
  if rs and id > rs.last_seen_id then rs.last_seen_id = id end
end

-- Pending proposals: paths the user hasn't resolved. Doubles as dedupe
-- so we don't re-prompt when the same proposed entry returns from a
-- catch-up fetch.
M.has_pending_proposal = function(alias, path)
  local rs = alias and run_states[alias]
  return rs and rs.pending_proposals[path] == true
end
M.add_pending_proposal = function(alias, path)
  local rs = ensure_run(alias)
  if rs then rs.pending_proposals[path] = true end
end
M.clear_pending_proposal = function(alias, path)
  local rs = alias and run_states[alias]
  if rs then rs.pending_proposals[path] = nil end
end
M.pending_proposal_count = function(alias)
  local rs = alias and run_states[alias]
  if not rs then return 0 end
  local n = 0
  for _ in pairs(rs.pending_proposals) do n = n + 1 end
  return n
end

M.rename_run = function(old_alias, new_alias)
  if run_states[old_alias] then
    run_states[new_alias] = run_states[old_alias]
    run_states[old_alias] = nil
  end
end

-- Interaction
M.has_interacted = function() return interacted end
M.mark_interacted = function() interacted = true end

-- Persona
M.get_persona_name = function() return persona_name end
M.set_persona_name = function(name) persona_name = name end

return M
