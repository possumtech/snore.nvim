local M = {}

local label_to_run = {}
local run_to_label = {}

M.get_label = function(run_id)
  return run_to_label[run_id]
end

M.get_run_id = function(label)
  return label_to_run[label]
end

M.set_label = function(run_id, label)
  if not run_id or not label then return end
  local old_label = run_to_label[run_id]
  if old_label then label_to_run[old_label] = nil end
  label_to_run[label] = run_id
  run_to_label[run_id] = label
end

M.list_labels = function()
  local labels = {}
  for label, _ in pairs(label_to_run) do
    table.insert(labels, label)
  end
  table.sort(labels)
  return labels
end

M.delete_label = function(label)
  local rid = label_to_run[label]
  if rid then
    label_to_run[label] = nil
    run_to_label[rid] = nil
  end
end

M.clear_project = function()
  label_to_run = {}
  run_to_label = {}
end

M.generate_auto_label = function(model_alias, is_fork, parent_id)
  local base = model_alias
  if is_fork and parent_id then
    local parent_label = run_to_label[parent_id] or model_alias
    base = parent_label .. "Fork"
  end

  if not label_to_run[base] then return base end

  local i = 2
  while label_to_run[base .. tostring(i)] do
    i = i + 1
  end
  return base .. tostring(i)
end

return M
