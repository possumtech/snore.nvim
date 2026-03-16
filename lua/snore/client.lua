local M = {}
local Job = require("plenary.job")
local background_job = nil
local is_initialized = false
local init_pending = false
local pending_queue = {}
local last_requests = {} -- Store metadata about sent requests

local function start_background_job()
  if background_job then return end

  local script_path = vim.fn.fnamemodify(debug.getinfo(1).source:sub(2), ":h") .. "/background_client.lua"

  background_job = Job:new({
    command = vim.v.progpath,
    args = { "--headless", "-u", "NONE", "--noplugin", "-c", "luafile " .. script_path },
    env = vim.tbl_extend("force", vim.fn.environ(), {
      LUA_PATH = package.path,
      LUA_CPATH = package.cpath,
    }),
    on_stdout = function(_, line)
      if not line or line == "" then return end
      local ok, payload = pcall(vim.json.decode, line)
      if ok and payload and payload.jsonrpc == "2.0" then
        -- Handle responses
        if payload.id then
          is_initialized = true
          init_pending = false
          vim.schedule(function() M.flush_queue() end)

          local req_meta = last_requests[payload.id] or {}
          local result = payload.result
          
          if result and type(result) == "table" then
            if result.run or result.turns then
              local run = result.run or { id = result.id or result.runId or payload.id, title = result.title or result.runTitle or "Run", turns = result.turns }
              vim.schedule(function()
                require("snore.ui").render_run(run)
              end)
              return
            end

            -- If the result is just metadata (context, job details) and has no content, ignore it
            if result.context and not (result.choices or result.response or result.content or result.turns or result.run) then
              return
            end

            -- Reconstruct a 'turn' from the result if it's not a notification
            local turn = {
              id = payload.id,
              run_id = result.runId or result.run_id or ("run-" .. payload.id),
              run_title = result.runTitle or result.run_title or req_meta.method or "Interaction",
              request_method = req_meta.method or "ASK",
              request = req_meta.prompt or "...",
              headers = vim.json.encode({ model = result.model, object = result.object, created = result.created }),
              usage = vim.json.encode(result.usage or {}),
              is_complete = true
            }

            -- Content extraction logic
            if result.choices and result.choices[1] and result.choices[1].message then
              turn.content = result.choices[1].message.content
              -- Extract reasoning if available in the new schema
              if result.choices[1].message.reasoning_details then
                turn.reasoning_content = vim.json.encode(result.choices[1].message.reasoning_details)
              elseif result.choices[1].message.reasoning_content then
                -- Support potential naming variation
                turn.reasoning_content = result.choices[1].message.reasoning_content
              end
            elseif result.response then
              turn.content = result.response
            elseif result.content then
              turn.content = result.content
            end

            if turn.content then
              vim.schedule(function()
                require("snore.ui").render_turn(turn)
              end)
            else
              vim.schedule(function()
                -- If we have something recognized but no content, it's a specific format issue
                local debug_info = vim.inspect(result)
                vim.notify("SNORE: Received response without recognizable content structure. Result: " .. debug_info:sub(1, 100), vim.log.levels.WARN)
              end)
            end
          elseif result ~= nil then
            vim.schedule(function()
              local debug_info = vim.inspect(result)
              vim.notify("SNORE: Received invalid result structure from server. Result: " .. debug_info:sub(1, 100), vim.log.levels.ERROR)
            end)
          end
        end

        -- Handle notifications (e.g. streaming turns)
        if payload.method then
          vim.schedule(function()
            local method = payload.method
            local params = payload.params or {}
            if method == "ui/turn" then
              -- Ensure turn has correct titles and grouping
              params.request_method = params.request_method or "ASK"
              params.run_id = params.runId or params.run_id
              params.run_title = params.runTitle or params.run_title
              require("snore.ui").render_turn(params)
            elseif method == "ui/run" then
              require("snore.ui").render_run(params)
            elseif method == "ui/render" then
              require("snore.ui").render(params.text, params.append)
            elseif method == "ui/notify" then
              vim.notify("SNORE: " .. tostring(params.text), params.level or vim.log.levels.INFO)
            elseif method == "editor/diff" then
              vim.notify("SNORE: Proposed change for " .. tostring(params.file), vim.log.levels.INFO)
            end
          end)
        end

        if payload.error then
          vim.schedule(function()
            local err_msg = tostring(payload.error.message)
            if err_msg:match("Connection") then
              init_pending = false
              is_initialized = false
              pending_queue = {}
            end
            vim.notify("SNORE Error: " .. err_msg, vim.log.levels.ERROR)
          end)
        end
      end
    end,
    on_stderr = function(_, line)
      if not line or line == "" then return end
      if line:match("^E%d+:") or line:match("deadly signal") or line:match("Nvim: Finished") then return end
      vim.schedule(function()
        vim.notify("SNORE Background Error: " .. line, vim.log.levels.ERROR)
      end)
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
    local json = table.remove(pending_queue, 1)
    background_job:send(json .. "\n")
  end
end

M.init_project = function()
  if init_pending or is_initialized then return end
  init_pending = true
  
  local project_path = vim.fn.getcwd()
  M.send("init", {
    projectPath = project_path,
    projectName = vim.fn.fnamemodify(project_path, ":t"),
    clientId = "nvim-" .. vim.loop.os_gethostname()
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

  local request = {
    jsonrpc = "2.0",
    method = method,
    params = params or {}
  }
  
  local id = nil
  if not is_notification then
    id = method .. "-" .. vim.fn.strftime("%Y%m%d%H%M%S") .. tostring(math.random(1000, 9999))
    request.id = id
    -- Store metadata for response reconstruction
    last_requests[id] = { method = method:upper(), prompt = params.prompt }
  end
  
  local json = vim.json.encode(request)

  if not is_initialized and method ~= "init" then
    table.insert(pending_queue, json)
    M.init_project()
    return
  end

  if background_job then
    background_job:send(json .. "\n")
  end
end

M.send_async = function(method, params, is_notification)
  vim.schedule(function()
    M.send(method, params, is_notification)
  end)
end

return M
