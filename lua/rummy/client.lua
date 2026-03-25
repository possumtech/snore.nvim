local M = {}
local Job = require("plenary.job")
local cfg = require("rummy.config")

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
local current_run_id = nil
local available_models = {}
local selected_model = nil
local active_skills = {}

M.get_model_display = function()
  if current_run_id then
    local label = require("rummy.storage").get_label(current_run_id)
    if label then return label end
  end
  return model_display
end

M.set_current_run_id = function(rid) current_run_id = rid end
M.get_current_run_id = function() return current_run_id end
M.get_available_models = function() return available_models end
M.set_selected_model = function(model) selected_model = model end
M.consume_selected_model = function()
  local m = selected_model
  selected_model = nil
  return m
end

M.get_active_skills = function() return active_skills end
M.set_skill_active = function(name, is_active) active_skills[name] = is_active or nil end
M.is_skill_active = function(name) return active_skills[name] == true end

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

local function clear_status()
  vim.schedule(function() vim.api.nvim_echo({{ "" }}, false, {}) end)
end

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
      local ok, payload = pcall(vim.json.decode, line)
      if ok and payload and payload.jsonrpc == "2.0" then
        if payload.id then
          is_initialized = true
          init_pending = false
          vim.schedule(function() M.flush_queue() end)

          local req_meta = last_requests[payload.id]
          local result = payload.result
          
          if req_meta and result then
            local method = tostring(req_meta.method):upper()
            
            log("DISPATCH response: method=" .. method .. " id=" .. tostring(payload.id))
            if method == "INIT" then
              log("INIT: project initialized")
            elseif method == "GETMODELS" then
              available_models = result
            elseif method == "DISCOVER" then
              log("DISCOVER: " .. vim.json.encode(result))
            else
              -- ask/act RPC results
              if result.status then
                log("STATUS: " .. tostring(result.status) .. " proposed=" .. tostring(result.proposed and #result.proposed or 0))
                if result.status == "proposed" and result.proposed then
                  vim.schedule(function()
                    local n = #result.proposed
                    vim.notify(string.format("%s: %d finding%s to resolve", M.get_model_display(), n, n == 1 and "" or "s"), vim.log.levels.INFO)
                  end)
                elseif result.status == "error" then
                  local turn_id = result.turn or result.sequence or payload.id
                  local log_msg = string.format("%s: %s (Turn %s)", M.get_model_display(), result.status, tostring(turn_id))
                  vim.schedule(function() vim.notify(log_msg, vim.log.levels.ERROR) end)
                end
              end
            end
          end
        elseif payload.method then
          vim.schedule(function()
            local method = payload.method
            local params = payload.params or {}
            log("DISPATCH notification: method=" .. method)
            if method == "run/step/completed" then
              clear_status()
              local old_run_id = current_run_id
              if params.runId then current_run_id = params.runId end
              if params.turn then
                local turn = params.turn
                local model_info = (type(params.model) == "table" and params.model) or (type(turn.model) == "table" and turn.model) or {}
                local display = model_info.alias or model_info.actual or params.model_display or params.modelDisplay or params.model or turn.model
                if display and display ~= vim.NIL and display ~= "" then
                  model_display = tostring(display)
                end

                -- Auto-labeling logic
                local storage = require("rummy.storage")
                if not storage.get_label(current_run_id) then
                  local req_meta = last_requests[payload.id] or {}
                  local is_fork = req_meta.params and req_meta.params.fork
                  local label = storage.generate_auto_label(M.get_model_display(), is_fork, old_run_id)
                  storage.set_label(current_run_id, label)
                end

                local assistant = turn.assistant or {}
                local summary = assistant.summary
                if summary and summary ~= vim.NIL and summary ~= "" then
                  vim.notify(M.get_model_display() .. ": " .. tostring(summary), vim.log.levels.INFO)
                end
                require("rummy.ui").render_json_turn(params.runId, params.turn)
              end
            elseif method == "ui/prompt" then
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
                  runId = params.runId or current_run_id,
                  resolution = {
                    category = "notification",
                    id = params.findingId,
                    action = "responded",
                    answer = answer,
                  },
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
            elseif method == "run/progress" then
              local model_info = (type(params.model) == "table") and params.model or {}
              local display = model_info.alias or model_info.actual
              if display and display ~= vim.NIL and display ~= "" then
                model_display = tostring(display)
              end
              local status = params.status or "thinking"
              local seq = params.turn or params.sequence
              local status_labels = {
                thinking = "Thinking…",
                processing = "Processing…",
                retrying = "Retrying (protocol violation)…",
              }
              local label = status_labels[status] or status
              local msg = M.get_model_display()
              if seq then msg = msg .. " [" .. tostring(seq) .. "]" end
              msg = msg .. ": " .. label
              vim.schedule(function()
                vim.api.nvim_echo({{ msg, status == "retrying" and "WarningMsg" or "None" }}, false, {})
              end)
            elseif method == "ui/render" then
              require("rummy.ui").render(params.text, params.append)
            elseif method == "ui/notify" then
              vim.notify(M.get_model_display() .. ": " .. tostring(params.text), params.level)
            elseif method == "editor/diff" then
              log("DIFF: " .. vim.json.encode(params))
              require("rummy.diff").push(params)
            elseif method == "run/env" or method == "run/run" then
              local kind = method == "run/env" and "env" or "run"
              log(kind:upper() .. ": " .. tostring(params.command))
              local function execute_and_resolve()
                local output = vim.fn.system(params.command)
                local is_error = vim.v.shell_error ~= 0
                M.send("run/resolve", {
                  runId = params.runId or current_run_id,
                  resolution = {
                    category = "command",
                    id = params.findingId,
                    action = "accepted",
                    output = output,
                    isError = is_error,
                  },
                })
              end
              if require("rummy.diff").is_yolo() then
                execute_and_resolve()
              else
                vim.ui.input({
                  prompt = M.get_model_display() .. " [" .. kind .. "]: " .. tostring(params.command) .. " [Enter=allow / ESC=deny]: ",
                }, function(input)
                  if input == nil then
                    M.send("run/resolve", {
                      runId = params.runId or current_run_id,
                      resolution = {
                        category = "command",
                        id = params.findingId,
                        action = "rejected",
                      },
                    })
                  else
                    execute_and_resolve()
                  end
                end)
              end
            end
          end)
        end
        if payload.error then
          log("ERROR: " .. tostring(payload.error.message))
          vim.schedule(function()
            if tostring(payload.error.message):match("Connection") then
              init_pending = false
              is_initialized = false
              pending_queue = {}
            end
            vim.notify(M.get_model_display() .. " Error: " .. tostring(payload.error.message), vim.log.levels.ERROR)
          end)
        end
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
      if code ~= 0 and code ~= 143 and code ~= 129 then
        vim.schedule(function()
          init_pending = false
          is_initialized = false
          pending_queue = {}
          vim.notify("Rummy Error: Background process exited with code " .. code .. ". Connection failed.", vim.log.levels.ERROR)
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
      if name ~= "" and vim.loop.fs_stat(name) then
        if not name:match("Rummy History$") and M.is_project_file(name) then
          table.insert(files, M.get_relative_path(name))
        end
      end
    end
  end
  return files
end

return M
