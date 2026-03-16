local M = {}
local Job = require("plenary.job")
local background_job = nil
local is_initialized = false
local init_pending = false
local pending_queue = {}
local last_requests = {} 
local project_context = {} 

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
          local method = tostring(req_meta.method):upper()
          if method == "INIT" then
            project_context = result.context or {}
            return 
          end
          local snore = result.snore or {}
          local choice = result.choices and result.choices[1]
          local turn = {
            id = payload.id,
            run_id = snore.runId or result.runId or result.run_id or payload.id,
            run_title = snore.runTitle or result.runTitle or result.run_title or snore.runId or result.runId or result.run_id or payload.id,
            request_method = tostring(req_meta.method):upper(),
            request = req_meta.prompt,
            headers = vim.json.encode({ model = result.model, object = result.object, created = result.created }),
            usage = vim.json.encode(result.usage),
            model = result.model,
            finish_reason = snore.finishReason or (choice and choice.finishReason),
            active_files = snore.activeFiles or result.activeFiles or result.active_files,
            diffs = snore.diffs or result.diffs or result.patches,
            content = choice and choice.message and choice.message.content or result.response or result.content,
            reasoning_content = choice and choice.message and (choice.message.reasoning or choice.message.reasoning_details),
            git_root = project_context.gitRoot or project_context.git_root,
            head_hash = project_context.headHash or project_context.head_hash,
            is_complete = true
          }
          vim.schedule(function() require("snore.ui").render_turn(turn) end)
        elseif payload.method then
          vim.schedule(function()
            local method = payload.method
            local params = payload.params or {}
            if method == "ui/turn" then
              params.request_method = tostring(params.request_method or "ASK"):upper()
              params.run_id = params.runId or params.run_id or ("run-" .. (params.id or "stream"))
              params.run_title = params.runTitle or params.run_title or params.run_id
              params.active_files = params.activeFiles or params.active_files
              params.finish_reason = params.finishReason or params.finish_reason
              params.git_root = project_context.gitRoot or project_context.git_root
              params.head_hash = project_context.headHash or project_context.head_hash
              require("snore.ui").render_turn(params)
            elseif method == "ui/run" then
              require("snore.ui").render_run(params)
            elseif method == "ui/render" then
              require("snore.ui").render(params.text, params.append)
            elseif method == "ui/notify" then
              vim.notify("SNORE: " .. tostring(params.text), params.level)
            elseif method == "editor/diff" then
              require("snore.ui").render_diff(params)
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
            vim.notify("SNORE Error: " .. tostring(payload.error.message), vim.log.levels.ERROR)
          end)
        end
      end
    end,
    on_stderr = function(_, line)
      if not line or line == "" or line:match("^E%d+:") or line:match("deadly signal") or line:match("Nvim: Finished") then return end
      vim.schedule(function() vim.notify("SNORE Background Error: " .. line, vim.log.levels.ERROR) end)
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
          vim.notify("SNORE Error: Background process exited with code " .. code .. ". Connection failed.", vim.log.levels.ERROR)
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

return M
