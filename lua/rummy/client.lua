local M = {}
local Job = require("plenary.job")
local cfg = require("rummy.config")

-- Recursively normalize server data at the JSON boundary.
-- Converts vim.NIL → nil, strips \r from strings.
-- Applied ONCE on every decoded payload before any handler touches it.
local function normalize(val)
  if val == vim.NIL then return nil end
  if type(val) == "string" then return val:gsub("\r", "") end
  if type(val) == "table" then
    local out = {}
    for k, v in pairs(val) do out[k] = normalize(v) end
    return out
  end
  return val
end

local function log(msg)
  local f = io.open(cfg.get("log_path"), "a")
  if f then
    f:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n")
    f:flush()
    f:close()
  end
end

local background_job = nil
local is_initialized = false
local init_pending = false
local pending_queue = {}
local last_requests = {} 
local project_path = nil
local model_display = "Rummy"
local current_run = nil
local available_models = {}
local selected_model = nil
local interacted = false
local persona_name = nil
local run_status = nil       -- "thinking" | "processing" | "retrying" | "completed"
local run_turn = nil         -- current turn sequence number
local run_status_text = nil  -- todo text or summary
local run_tokens_in = 0      -- cumulative from server
local run_tokens_out = 0     -- cumulative from server
local run_cost = nil         -- cumulative from server
local context_effective = nil -- current effective context limit (nil = model default)
local context_max = nil       -- model's max context window from telemetry

M.get_model_display = function()
  return current_run or model_display
end

M.notify = function(msg, level)
  interacted = true
  vim.notify(M.get_model_display() .. ": " .. msg, level or vim.log.levels.INFO)
  vim.cmd("redrawstatus")
end

M.has_interacted = function() return interacted end
M.mark_interacted = function() interacted = true end

M.set_current_run = function(rid) current_run = rid end
M.get_current_run = function() return current_run end
M.get_available_models = function() return available_models end
M.set_selected_model = function(model)
  selected_model = model
  if model then model_display = tostring(model) end
end
M.consume_selected_model = function()
  local m = selected_model
  selected_model = nil
  return m
end

-- Temperature: server owns state, we just send RPCs
M.set_temperature = function(t)
  M.send("setTemperature", { temperature = t })
end

-- Context: client does percent math, server stores absolute limit
M.get_context_effective = function() return context_effective end
M.get_context_max = function() return context_max end

M.context_down = function()
  if not context_effective then
    -- Need to fetch current value first
    M._context_callback = function(result)
      context_effective = result.effective
      if context_effective then
        local new_limit = math.floor(context_effective * 0.9)
        M.send("setContextLimit", { limit = new_limit })
      end
    end
    M.send("getContext", { model = model_display })
    return
  end
  local new_limit = math.floor(context_effective * 0.9)
  M.send("setContextLimit", { limit = new_limit })
end

M.context_up = function()
  if not context_effective then
    M._context_callback = function(result)
      context_effective = result.effective
      if context_effective then
        local new_limit = math.floor(context_effective * 1.1)
        M.send("setContextLimit", { limit = new_limit })
      end
    end
    M.send("getContext", { model = model_display })
    return
  end
  local new_limit = math.floor(context_effective * 1.1)
  M.send("setContextLimit", { limit = new_limit })
end

M.context_reset = function()
  context_effective = nil
  M.send("setContextLimit", { limit = vim.NIL })
end

-- Skills: server owns state, client queries via getSkills
M.query_skills = function(callback)
  -- Response handled in handle_response GETSKILLS branch
  M._skill_callback = callback
  M.send("getSkills", {})
end

M.get_persona_name = function() return persona_name end
M.set_persona_name = function(name) persona_name = name end

M.reset_run_stats = function()
  run_status = nil
  run_turn = nil
  run_status_text = nil
  run_tokens_in = 0
  run_tokens_out = 0
  run_cost = nil
  context_effective = nil
  context_max = nil
end

M.get_run_status = function() return run_status end
M.get_run_turn = function() return run_turn end
M.get_run_status_text = function() return run_status_text end
M.get_run_tokens = function() return run_tokens_in, run_tokens_out end
M.get_run_cost = function() return run_cost end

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

local augroup = vim.api.nvim_create_augroup("Rummy", { clear = true })
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = augroup,
  callback = function() M.stop() end,
})
vim.api.nvim_create_autocmd("BufEnter", {
  group = augroup,
  callback = function()
    if not interacted or not is_initialized then return end
    local name = vim.api.nvim_buf_get_name(0)
    if name == "" or not M.is_project_file(name) then return end
    local stat = vim.loop.fs_stat(name)
    if not stat or stat.type ~= "file" then return end
    local hud = require("rummy.hud")
    if not hud.get_buffer_visibility() then
      M.send("fileStatus", { pattern = M.get_relative_path(name) })
    end
  end,
})

local function clear_status()
  vim.schedule(function() vim.api.nvim_echo({{ "" }}, false, {}) end)
end

local function redraw_statusline()
  vim.cmd("redrawstatus")
end

local function safe_echo(text, hl)
  if #text > 70 then text = text:sub(1, 69) .. "…" end
  pcall(vim.api.nvim_echo, {{ text, hl or "None" }}, false, {})
end

-- Response/notification handlers (extracted for readability)

local function handle_response(payload)
  is_initialized = true
  init_pending = false
  vim.schedule(function() M.flush_queue() end)

  local req_meta = last_requests[payload.id]
  local result = payload.result
  if not req_meta or not result then return end

  local method = tostring(req_meta.method):upper()
  log("DISPATCH response: method=" .. method .. " id=" .. tostring(payload.id))

  if method == "INIT" then
    log("INIT: project initialized")
  elseif method == "GETMODELS" then
    available_models = result
  elseif method == "GETMODELINFO" then
    vim.schedule(function()
      if result.context_size then
        context_max = result.context_size
        if not context_effective then context_effective = result.context_size end
      end
      if result.alias then model_display = result.alias end
      redraw_statusline()
    end)
  elseif method == "DISCOVER" then
    log("DISCOVER: " .. vim.json.encode(result))
  elseif method == "GETRUNS" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      if #result == 0 then
        M.notify("No runs found", vim.log.levels.INFO)
        return
      end
      local items = {}
      local alias_map = {}
      for _, r in ipairs(result) do
        local alias = r.run or r
        local turn = r.turn or "?"
        local status = r.status or "?"
        local summary = r.summary or ""
        local label = alias .. " → Turn " .. tostring(turn) .. ": " .. status
        if summary ~= "" then
          label = label .. " — " .. summary:sub(1, 60)
        end
        table.insert(items, label)
        alias_map[label] = alias
      end
      vim.ui.select(items, { prompt = "Select Run:" }, function(choice)
        if not choice then return end
        local alias = alias_map[choice]
        M.set_current_run(alias)
        redraw_statusline()
        M.send("getRun", { run = alias })
      end)
    end)
  elseif method == "GETRUN" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      if result.run then current_run = result.run end
      if result.status then run_status = result.status end
      if result.turn then run_turn = result.turn end
      redraw_statusline()
      require("rummy.ui").render_run_detail(result)
    end)
  elseif method == "RUN/RENAME" then
    vim.schedule(function()
      if result.run then
        current_run = result.run
        require("rummy.ui").update_title()
        M.notify("Renamed to '" .. result.run .. "'")
        redraw_statusline()
        if M._rename_callback then
          M._rename_callback(result.run)
          M._rename_callback = nil
        end
      end
    end)
  elseif method == "STARTRUN" then
    vim.schedule(function()
      if result.run then
        current_run = result.run
        redraw_statusline()
        if M._startrun_callback then
          M._startrun_callback(result.run)
          M._startrun_callback = nil
        end
      end
    end)
  elseif method == "GETCONTEXT" then
    vim.schedule(function()
      if result.effective then
        context_effective = result.effective
      end
      if M._context_callback then
        M._context_callback(result)
        M._context_callback = nil
      end
    end)
  elseif method == "SETCONTEXTLIMIT" then
    vim.schedule(function()
      if result.context_limit then
        context_effective = result.context_limit
        M.notify("Context: " .. tostring(result.context_limit) .. " tokens")
      else
        context_effective = nil
        M.notify("Context: reset to model default")
      end
      redraw_statusline()
    end)
  elseif method == "GETSKILLS" then
    vim.schedule(function()
      if M._skill_callback and type(result) == "table" then
        M._skill_callback(result)
        M._skill_callback = nil
      end
    end)
  elseif method == "FILESTATUS" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      local state_map = { full = "active", symbols = "read_only" }
      local hud = require("rummy.hud")
      for _, entry in ipairs(result) do
        local vis = state_map[entry.state]
        if vis then
          local path = entry.path
          for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_loaded(buf) then
              local name = M.get_relative_path(vim.api.nvim_buf_get_name(buf))
              if name == path then
                hud.mark_buffer(vis, buf)
              end
            end
          end
        end
      end
      redraw_statusline()
    end)
  elseif result.status then
    log("STATUS: " .. tostring(result.status))
    run_status = result.status
    if result.run then current_run = result.run end
    if result.turn then run_turn = result.turn end
    vim.schedule(function()
      redraw_statusline()
      require("rummy.ui").on_run_state(current_run, result)
    end)
    if result.status == "proposed" then
      vim.schedule(function()
        vim.notify(string.format("%s: findings to resolve", M.get_model_display()), vim.log.levels.INFO)
      end)
    elseif result.status == "error" then
      local turn_id = result.turn or result.sequence or payload.id
      local msg = string.format("%s: %s (Turn %s)", M.get_model_display(), result.status, tostring(turn_id))
      vim.schedule(function() vim.notify(msg, vim.log.levels.ERROR) end)
    end
  end
end

-- Process a single proposed item from run/state
-- Server contract: { path, type, meta }
local function resolve_proposed(run, item)
  local tool = item.type or ""
  local path = item.path
  local meta = item.meta or {}

  local function accept(extra)
    local res = { path = path, action = "accept" }
    if extra then for k, v in pairs(extra) do res[k] = v end end
    M.send("run/resolve", { run = run, resolution = res })
  end

  local function reject(output)
    M.send("run/resolve", { run = run, resolution = { path = path, action = "reject", output = output } })
  end

  if tool == "write" or tool == "create" then
    require("rummy.diff").push({
      key = path,
      tool = tool,
      file = meta.file or "",
      patch = meta.patch,
      run = run,
    })

  elseif tool == "delete" then
    local target = meta.path or ""
    if require("rummy.diff").is_yolo() or require("rummy.wizard").should_auto_accept(target) then
      local abs = vim.fn.fnamemodify(target, ":p")
      if vim.fn.filereadable(abs) == 1 then
        vim.fn.delete(abs)
        accept()
        vim.schedule(function()
          M.notify("Deleted " .. target)
        end)
      else
        reject("file not found")
      end
      return
    end
    vim.schedule(function()
      vim.ui.input({
        prompt = M.get_model_display() .. " [delete]: " .. target .. " [Enter=allow / ESC=deny]: ",
      }, function(input)
        if input == nil then reject() else
          local abs = vim.fn.fnamemodify(target, ":p")
          if vim.fn.filereadable(abs) == 1 then
            vim.fn.delete(abs)
            accept()
          else
            reject("file not found")
          end
        end
      end)
    end)

  elseif tool == "move" or tool == "copy" then
    local from = meta.from or ""
    local to = meta.to or ""
    local is_move = meta.isMove
    local label = is_move and "move" or "copy"

    local function do_op()
      local abs_from = vim.fn.fnamemodify(from, ":p")
      local abs_to = vim.fn.fnamemodify(to, ":p")
      if vim.fn.filereadable(abs_from) ~= 1 then
        reject("source not found")
        return
      end
      vim.fn.mkdir(vim.fn.fnamemodify(abs_to, ":h"), "p")
      local content = vim.fn.readfile(abs_from)
      if vim.fn.writefile(content, abs_to) ~= 0 then
        reject("write failed")
        return
      end
      if is_move then vim.fn.delete(abs_from) end
      accept()
      vim.schedule(function()
        M.notify(label .. ": " .. from .. " → " .. to)
      end)
    end

    if require("rummy.diff").is_yolo() or require("rummy.wizard").should_auto_accept(from) then
      do_op()
      return
    end
    vim.schedule(function()
      vim.ui.input({
        prompt = M.get_model_display() .. " [" .. label .. "]: " .. from .. " → " .. to .. " [Enter=allow / ESC=deny]: ",
      }, function(input)
        if input == nil then reject() else do_op() end
      end)
    end)

  elseif tool == "env" or tool == "run" then
    local command = meta.command or ""
    log(tool:upper() .. ": " .. command)

    local function execute_and_confirm()
      local output = vim.fn.system(command)
      if require("rummy.diff").is_yolo() then
        accept({ output = output })
        return
      end
      local preview = output:sub(1, 200)
      if #output > 200 then preview = preview .. "…" end
      vim.ui.input({
        prompt = M.get_model_display() .. " [" .. tool .. "] output: " .. preview:gsub("\n", " ") .. " [Enter=send / ESC=withhold]: ",
      }, function(confirm)
        if confirm == nil then reject() else
          accept({ output = output })
        end
      end)
    end

    if require("rummy.diff").is_yolo() then
      execute_and_confirm()
    else
      vim.ui.input({
        prompt = M.get_model_display() .. " [" .. tool .. "]: " .. command .. " [Enter=allow / ESC=deny]: ",
      }, function(input)
        if input == nil then reject() else execute_and_confirm() end
      end)
    end

  elseif tool == "ask_user" then
    local question = meta.question or "?"
    local options = {}
    if type(meta.options) == "table" then
      for _, opt in ipairs(meta.options) do
        if type(opt) == "table" and opt.label then
          if not opt.label:match("^Other") then table.insert(options, opt.label) end
        elseif type(opt) == "string" then
          if not opt:match("^Other") then table.insert(options, opt) end
        end
      end
    end
    table.insert(options, "Other - Free Response")

    vim.ui.select(options, {
      prompt = M.get_model_display() .. ": " .. question,
    }, function(choice)
      if not choice then return end
      if choice:match("^Other") then
        vim.ui.input({ prompt = M.get_model_display() .. ": " }, function(input)
          if input then accept({ output = input }) end
        end)
      else
        accept({ output = choice })
      end
    end)
  end
end

local function handle_run_state(params)
  -- Update run state
  if params.run then
    if params.run ~= current_run then M.reset_run_stats() end
    current_run = params.run
  end

  run_turn = params.turn or run_turn
  run_status = params.status or run_status

  -- Read summary
  if params.summary and params.summary ~= "" then
    run_status_text = params.summary
  end

  -- Read telemetry
  local tel = params.telemetry or {}
  if tel.prompt_tokens then run_tokens_in = tel.prompt_tokens end
  if tel.completion_tokens then run_tokens_out = tel.completion_tokens end
  if tel.cost then run_cost = tel.cost end
  if tel.modelAlias and tel.modelAlias ~= "" then
    model_display = tel.modelAlias
  end
  if tel.context_size then
    context_max = tel.context_size
    if not context_effective then context_effective = tel.context_size end
  end

  -- Notify modal (re-fetches getRun if visible)
  require("rummy.ui").on_run_state(params.run, params)
  local hud = require("rummy.hud")
  hud.clear_all_virtual_text()
  redraw_statusline()

  -- HUD + cmdline for summary
  if run_status_text then
    hud.show("󰄬 " .. run_status_text)
    safe_echo(M.get_model_display() .. ": " .. run_status_text)
  end

  -- Toast update entries
  local history = params.history or {}
  for _, item in ipairs(history) do
    if type(item) == "table" then
      local tool = item.tool or (item.path and item.path:match("^(.-)://")) or ""
      if tool == "update" and item.value and item.value ~= "" then
        hud.show("󱎘 " .. item.value)
      end
    end
  end

  -- Process proposed items
  local proposed = params.proposed or {}
  for _, item in ipairs(proposed) do
    resolve_proposed(params.run, item)
  end
end

local function handle_run_progress(params)
  if params.run then
    if params.run ~= current_run then M.reset_run_stats() end
    current_run = params.run
  end
  local model_info = (type(params.model) == "table") and params.model or {}
  local display = model_info.alias or model_info.actual
  if display and display ~= "" then
    model_display = tostring(display)
  end
  local status = params.status or "thinking"
  local seq = params.turn or params.sequence
  run_status = status
  if seq then run_turn = seq end

  -- Clear stale status text only at the start of a new run (turn 0)
  if status == "thinking" and seq == 0 then
    run_status_text = nil
  end

  local msg = M.get_model_display()
  if seq then msg = msg .. " [" .. tostring(seq) .. "]" end
  if status == "retrying" then
    msg = msg .. ": Retrying (protocol violation)…"
  elseif run_status_text then
    msg = msg .. ": " .. run_status_text
  else
    msg = msg .. ": …"
  end
  vim.schedule(function()
    safe_echo(msg, status == "retrying" and "WarningMsg" or nil)
    redraw_statusline()

    -- Show virtual text on project buffers during active turns
    local hud = require("rummy.hud")
    local status_icon = ({ thinking = "󰔟", processing = "󱎘", retrying = "" })[status] or ""
    local vtext = status_icon .. " " .. M.get_model_display()
    if seq then vtext = vtext .. " [" .. tostring(seq) .. "]" end
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and M.is_project_file(vim.api.nvim_buf_get_name(buf)) then
        hud.set_virtual_text(buf, vtext)
      end
    end
  end)
end

local function handle_error(payload)
  log("ERROR: " .. tostring(payload.error.message))
  vim.schedule(function()
    if tostring(payload.error.message):match("Connection") then
      init_pending = false
      is_initialized = false
      pending_queue = {}
    end
    run_status = "error"
    run_status_text = tostring(payload.error.message)
    local msg = M.get_model_display() .. " Error: " .. run_status_text
    require("rummy.hud").show(" " .. msg)
    safe_echo(msg, "ErrorMsg")
    redraw_statusline()
  end)
end

local function handle_notification(payload)
  local method = payload.method
  if not method then return end
  local params = payload.params or {}
  log("DISPATCH notification: method=" .. method)

  if method == "run/state" then handle_run_state(params)
  elseif method == "run/progress" then handle_run_progress(params)
  elseif method == "ui/render" then require("rummy.ui").render(params.text, params.append)
  elseif method == "ui/notify" then vim.notify(M.get_model_display() .. ": " .. tostring(params.text), params.level)
  end
end

-- Background process

local function start_background_job()
  if background_job then return end
  local script_path = vim.fn.fnamemodify(debug.getinfo(1).source:sub(2), ":h") .. "/background_client.lua"
  background_job = Job:new({
    command = vim.v.progpath,
    args = { "--headless", "-u", "NONE", "--noplugin", "-c", "luafile " .. script_path },
    env = vim.tbl_extend("force", vim.fn.environ(), {
      LUA_PATH = package.path,
      LUA_CPATH = package.cpath,
      RUMMY_HOST = cfg.get("host"),
      RUMMY_PORT = tostring(cfg.get("port")),
      RUMMY_LOG_PATH = cfg.get("background_log_path"),
    }),
    on_stdout = function(_, line)
      if not line or line == "" then return end
      log("RECV: " .. line)
      local decode_ok, payload = pcall(vim.json.decode, line)
      if not decode_ok or not payload or payload.jsonrpc ~= "2.0" then return end

      -- Normalize at the boundary: vim.NIL → nil, \r stripped from strings
      payload = normalize(payload)

      if payload.id then
        local ok, err = pcall(handle_response, payload)
        if not ok then log("HANDLER ERROR (response): " .. tostring(err)) end
      end
      if payload.method then
        vim.schedule(function()
          local ok, err = pcall(handle_notification, payload)
          if not ok then log("HANDLER ERROR (notification): " .. tostring(err)) end
        end)
      end
      if payload.error then
        pcall(handle_error, payload)
      end
    end,
    on_stderr = function(_, line)
      if not line or line == "" or line:match("^E%d+:") or line:match("deadly signal") or line:match("Nvim: Finished") or line:match("^From Nvim:") or line:match("^Valid frame received") then return end
      vim.schedule(function() vim.notify("Rummy Background Error: " .. line, vim.log.levels.ERROR) end)
    end,
    on_exit = function(_, code)
      background_job = nil
      is_initialized = false
      init_pending = false
      if code and code ~= 0 and code ~= 143 and code ~= 129 then
        vim.schedule(function()
          log("Background process exited with code " .. tostring(code) .. " — will reconnect on next command")
        end)
      end
    end,
  })
  background_job:start()
end

M.flush_queue = function()
  if not background_job then return end
  while #pending_queue > 0 do
    background_job:send(table.remove(pending_queue, 1) .. "\n")
  end
end

M.init_project = function()
  if init_pending or is_initialized then return end
  init_pending = true
  project_path = vim.fn.fnamemodify(vim.fn.getcwd(), ":p")
  M.send("init", { 
    projectPath = project_path, 
    projectName = vim.fn.fnamemodify(project_path, ":t"), 
    clientId = "nvim-" .. vim.loop.os_gethostname(),
    projectBufferFiles = M.get_project_buffer_files()
  })
end

M.stop = function()
  if background_job then
    background_job:shutdown()
    background_job = nil
    is_initialized = false
    init_pending = false
    pending_queue = {}
  end
end

M.send = function(method, params, is_notification)
  interacted = true
  start_background_job()
  local request = { jsonrpc = "2.0", method = method, params = params or {} }
  if not is_notification then
    local id = method .. "-" .. vim.fn.strftime("%Y%m%d%H%M%S") .. tostring(math.random(1000, 9999))
    request.id = id
    last_requests[id] = { method = method:upper(), prompt = params.prompt }
  end
  local json = vim.json.encode(request)
  log("SEND: " .. json)
  if not is_initialized and method ~= "init" then
    table.insert(pending_queue, json)
    M.init_project()
    return
  end
  if background_job then background_job:send(json .. "\n") end
end

M.send_async = function(method, params, is_notification)
  vim.schedule(function() M.send(method, params, is_notification) end)
end

M.get_project_buffer_files = function()
  if not project_path then return {} end
  local files = {}
  local bufs = vim.api.nvim_list_bufs()
  for _, buf in ipairs(bufs) do
    if vim.api.nvim_buf_is_loaded(buf) then
      local name = vim.api.nvim_buf_get_name(buf)
      local stat = name ~= "" and vim.loop.fs_stat(name)
      if stat and stat.type == "file" then
        if not name:match("Rummy History$") and M.is_project_file(name) then
          table.insert(files, M.get_relative_path(name))
        end
      end
    end
  end
  return files
end

-- Test hooks (internal use only)
M._test_handle_notification = function(payload)
  handle_notification(normalize(payload))
end
M._test_normalize = normalize

return M
