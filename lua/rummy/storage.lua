local M = {}
local labels_path = vim.fn.stdpath("data") .. "/rummy_labels.json"

local function load_all()
  local f = io.open(labels_path, "r")
  if not f then return {} end
  local content = f:read("*a")
  f:close()
  local ok, data = pcall(vim.json.decode, content)
  return ok and data or {}
end

local function save_all(data)
  local f = io.open(labels_path, "w")
  if f then
    f:write(vim.json.encode(data))
    f:close()
  end
end

local function get_project_key()
  return vim.fn.fnamemodify(vim.fn.getcwd(), ":p")
end

M.get_label = function(run_id)
  local data = load_all()
  local proj = data[get_project_key()] or { run_to_label = {} }
  return proj.run_to_label[run_id]
end

M.get_run_id = function(label)
  local data = load_all()
  local proj = data[get_project_key()] or { label_to_run = {} }
  return proj.label_to_run[label]
end

M.set_label = function(run_id, label)
  if not run_id or not label then return end
  local data = load_all()
  local pk = get_project_key()
  data[pk] = data[pk] or { label_to_run = {}, run_to_label = {} }
  
  -- Remove old label mapping if it exists for this run
  local old_label = data[pk].run_to_label[run_id]
  if old_label then data[pk].label_to_run[old_label] = nil end
  
  data[pk].label_to_run[label] = run_id
  data[pk].run_to_label[run_id] = label
  save_all(data)
end

M.list_labels = function()
  local data = load_all()
  local proj = data[get_project_key()] or { label_to_run = {} }
  local labels = {}
  for label, _ in pairs(proj.label_to_run) do
    table.insert(labels, label)
  end
  table.sort(labels)
  return labels
end

M.delete_label = function(label)
  local data = load_all()
  local pk = get_project_key()
  local proj = data[pk]
  if proj and proj.label_to_run[label] then
    local rid = proj.label_to_run[label]
    proj.label_to_run[label] = nil
    proj.run_to_label[rid] = nil
    save_all(data)
  end
end

M.clear_project = function()
  local data = load_all()
  data[get_project_key()] = nil
  save_all(data)
end

M.generate_auto_label = function(model_alias, is_fork, parent_id)
  local data = load_all()
  local pk = get_project_key()
  local proj = data[pk] or { label_to_run = {}, run_to_label = {} }
  
  local base = model_alias
  if is_fork and parent_id then
    local parent_label = proj.run_to_label[parent_id] or model_alias
    base = parent_label .. "Fork"
  end

  if not proj.label_to_run[base] then return base end

  local i = 2
  while proj.label_to_run[base .. tostring(i)] do
    i = i + 1
  end
  return base .. tostring(i)
end

return M
