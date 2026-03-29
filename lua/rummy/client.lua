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

M.get_model_display = function()
  return current_run or model_display
end

M.notify = function(msg, level)
  interacted = true
  vim.notify(M.get_model_display() .. ": " .. msg, level or vim.log.levels.INFO)
  vim.cmd("redrawstatus")
end

M.has_interacted = function() return interacted end

M.set_current_run = function(rid) current_run = rid end
M.get_current_run = function() return current_run end
M.get_available_models = function() return available_models end
M.set_selected_model = function(model)
  selected_model = model
  if model then
    model_display = tostring(model)
    current_run = nil
    M.reset_run_stats()
  end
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
      M.send("fileStatus", { path = M.get_relative_path(name) })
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
  local max = vim.o.columns * vim.o.cmdheight - 1
  if #text > max then text = text:sub(1, max - 1) .. "…" end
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
  elseif method == "DISCOVER" then
    log("DISCOVER: " .. vim.json.encode(result))
  elseif method == "GETRUNS" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      local items = {}
      for _, r in ipairs(result) do
        table.insert(items, r.run or r)
      end
      if #items == 0 then
        M.notify("No runs found", vim.log.levels.INFO)
        return
      end
      vim.ui.select(items, {
        prompt = "Select Run:",
        format_item = function(item)
          for _, r in ipairs(result) do
            if (r.run or r) == item then
              return item .. " (" .. (r.type or "?") .. ", " .. (r.status or "?") .. ")"
            end
          end
          return item
        end,
      }, function(choice)
        if choice then
          M.set_current_run(choice)
          require("rummy.ui").show_run(choice)
          M.notify("Switched to run '" .. choice .. "'")
          redraw_statusline()
        end
      end)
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
      local vis = result.fidelity
      if vis then
        local path = result.path
        local hud = require("rummy.hud")
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_loaded(buf) then
            local name = M.get_relative_path(vim.api.nvim_buf_get_name(buf))
            if name == path then
              hud.mark_buffer(vis, buf)
            end
          end
        end
      end
      redraw_statusline()
    end)
  elseif result.status then
    log("STATUS: " .. tostring(result.status) .. " proposed=" .. tostring(result.proposed and #result.proposed or 0))
    if result.status == "proposed" and result.proposed then
      vim.schedule(function()
        local n = #result.proposed
        vim.notify(string.format("%s: %d finding%s to resolve", M.get_model_display(), n, n == 1 and "" or "s"), vim.log.levels.INFO)
      end)
    elseif result.status == "error" then
      local turn_id = result.turn or result.sequence or payload.id
      local msg = string.format("%s: %s (Turn %s)", M.get_model_display(), result.status, tostring(turn_id))
      vim.schedule(function() vim.notify(msg, vim.log.levels.ERROR) end)
    end
  end
end

local function handle_run_completed(params, payload)
  local old_run = current_run
  if params.run then
    if params.run ~= current_run then M.reset_run_stats() end
    current_run = params.run
  end
  if not params.turn then return end

  local turn = params.turn
  local model_info = (type(params.model) == "table" and params.model) or (type(turn.model) == "table" and turn.model) or {}
  local display = model_info.alias or model_info.actual
  if display and display ~= "" then
    model_display = tostring(display)
  end

  local assistant = turn.assistant or {}
  -- Server sends cumulative usage in turn.usage
  local cumulative = turn.usage or {}
  if cumulative.prompt_tokens then run_tokens_in = cumulative.prompt_tokens end
  if cumulative.completion_tokens then run_tokens_out = cumulative.completion_tokens end
  if cumulative.cost then run_cost = cumulative.cost end

  run_turn = turn.sequence or run_turn
  run_status = "completed"
  local summary = assistant.summary
  if summary and summary ~= "" then
    run_status_text = summary
  else
    -- Fall back through: next_todo → known (where the model often puts its answer)
    local next_todo = assistant.next_todo
    if next_todo and type(next_todo) == "table" then
      local desc = next_todo.description or next_todo.text
      if not desc then
        local tool = next_todo.tool
        local arg = next_todo.argument
        if tool and arg then desc = tool .. ": " .. arg
        elseif arg then desc = arg
        elseif tool then desc = tool
        end
      end
      run_status_text = desc
    elseif assistant.known then
      local known = assistant.known
      if type(known) == "table" then
        known = table.concat(known, ", ")
      end
      if known and known ~= "" then
        run_status_text = tostring(known)
      end
    end
  end

  local hud = require("rummy.hud")
  local display_text = summary or run_status_text
  if display_text then
    hud.show((summary and "󰄬 " or "󰔟 ") .. display_text)
  end
  hud.clear_all_virtual_text()
  require("rummy.ui").render_json_turn(params.run, params.turn)
  redraw_statusline()

  -- Echo LAST so it persists on cmdline after all UI operations
  if display_text then
    safe_echo(M.get_model_display() .. ": " .. display_text)
  end
end

local function handle_ui_prompt(params)
  local raw_options = params.options or {}
  local labels = {}
  for _, opt in ipairs(raw_options) do
    if not opt.label:match("^Other") then
      table.insert(labels, opt.label)
    end
  end
  table.insert(labels, "Other - Free Response")

  local function send_answer(answer)
    M.send("run/resolve", {
      run = params.run or current_run,
      resolution = { category = "notification", id = params.findingId, action = "responded", answer = answer },
    })
  end

  vim.ui.select(labels, {
    prompt = M.get_model_display() .. ": " .. (params.question or "?"),
  }, function(choice)
    if not choice then return end
    if choice:match("^Other") then
      vim.ui.input({ prompt = M.get_model_display() .. ": " }, function(input)
        if input then send_answer(input) end
      end)
    else
      send_answer(choice)
    end
  end)
end

local function handle_run_progress(params)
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

local function handle_command(method, params)
  local kind = method == "run/env" and "env" or "run"
  log(kind:upper() .. ": " .. tostring(params.command))

  local function reject()
    M.send("run/resolve", {
      run = params.run or current_run,
      resolution = { category = "command", id = params.findingId, action = "rejected" },
    })
  end

  local function execute_and_confirm()
    local output = vim.fn.system(params.command)
    local is_error = vim.v.shell_error ~= 0

    if require("rummy.diff").is_yolo() then
      M.send("run/resolve", {
        run = params.run or current_run,
        resolution = { category = "command", id = params.findingId, action = "accepted", output = output, isError = is_error },
      })
      return
    end

    -- Show output and ask whether to send it back
    local preview = output:sub(1, 200)
    if #output > 200 then preview = preview .. "…" end
    vim.ui.input({
      prompt = M.get_model_display() .. " [" .. kind .. "] output (" .. #output .. " bytes): " .. preview:gsub("\n", " ") .. " [Enter=send / ESC=withhold]: ",
    }, function(confirm)
      if confirm == nil then
        reject()
      else
        M.send("run/resolve", {
          run = params.run or current_run,
          resolution = { category = "command", id = params.findingId, action = "accepted", output = output, isError = is_error },
        })
      end
    end)
  end

  if require("rummy.diff").is_yolo() then
    execute_and_confirm()
  else
    vim.ui.input({
      prompt = M.get_model_display() .. " [" .. kind .. "]: " .. tostring(params.command) .. " [Enter=allow / ESC=deny]: ",
    }, function(input)
      if input == nil then
        reject()
      else
        execute_and_confirm()
      end
    end)
  end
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

  if method == "run/step/completed" then handle_run_completed(params, payload)
  elseif method == "ui/prompt" then handle_ui_prompt(params)
  elseif method == "run/progress" then handle_run_progress(params)
  elseif method == "ui/render" then require("rummy.ui").render(params.text, params.append)
  elseif method == "ui/notify" then vim.notify(M.get_model_display() .. ": " .. tostring(params.text), params.level)
  elseif method == "editor/diff" then log("DIFF: " .. vim.json.encode(params)); require("rummy.diff").push(params)
  elseif method == "run/env" or method == "run/run" then handle_command(method, params)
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
