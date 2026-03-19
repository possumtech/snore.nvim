local M = {}
local Job = require("plenary.job")
local background_job = nil
local is_initialized = false
local init_pending = false
local pending_queue = {}
local last_requests = {} 
local project_context = {} 
local run_sequences = {} -- run_id -> last_sequence

local function start_background_job()
  if background_job then return end
  local script_path = vim.fn.fnamemodify(debug.getinfo(1).source:sub(2), ":h") .. "/background_client.lua"
  background_job = Job:new({
    command = vim.v.progpath,
    args = { "--headless", "-u", "NONE", "--noplugin", "-c", "luafile " .. script_path },
    env = vim.tbl_extend("force", vim.fn.environ(), { LUA_PATH = package.path, LUA_CPATH = package.cpath }),
    on_stdout = function(_, line)
      if not line or line == "" then return end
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
            
            if method == "INIT" then
              project_context = result.context or {}
            else
              local model_info = result.model or {}
              local model_name = type(model_info) == "table" and model_info.display or tostring(model_info)
              
              local run_id = result.runId or payload.id
              -- For the final result, we use the CURRENT sequence number 
              -- instead of incrementing, to OVERWRITE the last XML turn snapshot.
              local seq = run_sequences[run_id] or 0
              run_sequences[run_id] = seq

              local turn = {
                id = run_id .. "-" .. seq,
                display_id = seq,
                run_id = run_id,
                run_title = result.runTitle or result.runId or run_id,
                request_method = method,
                request = req_meta.prompt,
                headers = vim.json.encode({ 
                  model = result.model,
                  finishReason = result.finishReason,
                  usage = result.usage
                }),
                usage = vim.json.encode(result.usage),
                model = model_name,
                finish_reason = result.finishReason,
                system = result.systemPrompt or result.system,
                active_files = result.activeFiles or result.active_files,
                full_history = result.fullHistory or result.history,
                diffs = result.diffs or result.patches,
                commands = result.commands,
                content = result.content,
                reasoning_content = result.reasoning,
                git_root = project_context.gitRoot or project_context.git_root,
                head_hash = project_context.headHash or project_context.head_hash,
                is_complete = true
              }
              vim.schedule(function() require("rummy.ui").render_turn(turn) end)
            end
          end
        elseif payload.method then
          vim.schedule(function()
            local method = payload.method
            local params = payload.params or {}
            if method == "ui/turn" then
              local model_info = params.model or {}
              local model_name = type(model_info) == "table" and model_info.display or tostring(model_info)
              
              params.model = model_name
              params.request_method = tostring(params.request_method or "ASK"):upper()
              params.run_id = params.runId or params.run_id or ("run-" .. (params.id or "stream"))
              params.run_title = params.runTitle or params.run_title or params.run_id
              params.active_files = params.activeFiles or params.active_files
              params.system = params.systemPrompt or params.system
              params.full_history = params.fullHistory or params.history
              params.finish_reason = params.finishReason or params.finish_reason
              params.git_root = project_context.gitRoot or project_context.git_root
              params.head_hash = project_context.headHash or project_context.head_hash
              require("rummy.ui").render_turn(params)
            elseif method == "ui/run" then
              require("rummy.ui").render_run(params)
            elseif method == "ui/render" then
              require("rummy.ui").render(params.text, params.append)
            elseif method == "run/step/completed" then
              if params.turnXml then
                local seq = params.turnXml:match('sequence="([^"]+)"')
                if seq then run_sequences[params.runId] = tonumber(seq) end
                require("rummy.ui").render_xml_turn(params.runId, params.turnXml)
              end
            elseif method == "ui/notify" then
              vim.notify("Rummy: " .. tostring(params.text), params.level)
            elseif method == "editor/diff" then
              require("rummy.ui").render_diff(params)
            end
          end)
        end
        if payload.error then
          vim.schedule(function()
            if tostring(payload.error.message):match("Connection") then
              init_pending = false
              is_initialized = false
              pending_queue = {}
            end
            vim.notify("Rummy Error: " .. tostring(payload.error.message), vim.log.levels.ERROR)
          end)
        end
      end
    end,
    on_stderr = function(_, line)
      if not line or line == "" or line:match("^E%d+:") or line:match("deadly signal") or line:match("Nvim: Finished") then return end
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
  local path = vim.fn.getcwd()
  M.send("init", { projectPath = path, projectName = vim.fn.fnamemodify(path, ":t"), clientId = "nvim-" .. vim.loop.os_gethostname() })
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

M.get_discovery_metadata = function()
  return discovery_metadata
end

return M
