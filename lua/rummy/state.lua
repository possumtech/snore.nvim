-- Pure state container. No side effects, no requires of rummy modules.

local M = {}

local project_path = nil
local model_display = "Rummy"
local current_run = nil
local available_models = {}
local selected_model = nil
local interacted = false
local persona_name = nil
local run_status = nil
local run_turn = nil
local run_status_text = nil
local run_tokens_in = 0
local run_tokens_out = 0
local turn_tokens = 0
local run_cost = nil
local context_effective = nil
local context_max = nil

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

-- Model
M.get_model_display = function() return current_run or model_display end
M.set_model_display = function(d) model_display = d end
M.get_available_models = function() return available_models end
M.set_available_models = function(m) available_models = m end
M.get_selected_model = function() return selected_model end
M.set_selected_model = function(model)
  selected_model = model
  if model then model_display = tostring(model) end
end
M.consume_selected_model = function()
  local m = selected_model
  selected_model = nil
  return m
end

-- Run
local run_model = nil
M.get_current_run = function() return current_run end
M.set_current_run = function(rid) current_run = rid end
M.get_run_model = function() return run_model end
M.set_run_model = function(m) run_model = m end
M.get_run_status = function() return run_status end
M.set_run_status = function(s) run_status = s end
M.get_run_turn = function() return run_turn end
M.set_run_turn = function(t) run_turn = t end
M.get_run_status_text = function() return run_status_text end
M.set_run_status_text = function(t) run_status_text = t end
M.get_run_tokens = function() return run_tokens_in, run_tokens_out end
M.set_run_tokens = function(i, o) run_tokens_in = i; run_tokens_out = o end
M.get_turn_tokens = function() return turn_tokens end
M.set_turn_tokens = function(t) turn_tokens = t end
M.get_run_cost = function() return run_cost end
M.set_run_cost = function(c) run_cost = c end

M.reset_run_stats = function()
  run_model = nil
  run_status = nil
  run_turn = nil
  run_status_text = nil
  run_tokens_in = 0
  run_tokens_out = 0
  turn_tokens = 0
  run_cost = nil
  context_effective = nil
  context_max = nil
end

-- Interaction
M.has_interacted = function() return interacted end
M.mark_interacted = function() interacted = true end

-- Persona
M.get_persona_name = function() return persona_name end
M.set_persona_name = function(name) persona_name = name end

-- Context
M.get_context_effective = function() return context_effective end
M.set_context_effective = function(v) context_effective = v end
M.get_context_max = function() return context_max end
M.set_context_max = function(v) context_max = v end

return M
