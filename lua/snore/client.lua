local M = {}
local Job = require("plenary.job")
local background_job = nil
local is_initialized = false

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
        vim.schedule(function()
          local method = payload.method
          local params = payload.params or {}
          if method == "ui/display" then
            require("snore.ui").display(params.text)
          elseif method == "ui/notify" then
            vim.notify("SNORE: " .. tostring(params.text), params.level or vim.log.levels.INFO)
          end
        end)
      end
    end,
    on_stderr = function(_, line)
      if not line or line == "" then return end
      vim.schedule(function()
        vim.notify("SNORE Background Error: " .. line, vim.log.levels.ERROR)
      end)
    end,
    on_exit = function(_, code)
      background_job = nil
      is_initialized = false
      if code ~= 0 then
        vim.schedule(function()
          vim.notify("SNORE Background Process exited with code " .. code, vim.log.levels.ERROR)
        end)
      end
    end,
  })
  background_job:start()
end

M.init_project = function()
  local project_path = vim.fn.getcwd()
  local project_name = vim.fn.fnamemodify(project_path, ":t")
  M.send("init", {
    projectPath = project_path,
    projectName = project_name,
    clientId = "nvim-" .. vim.loop.os_gethostname()
  })
  is_initialized = true
end

M.send = function(method, params, is_notification)
  start_background_job()

  -- Lazy Auto-Init
  if not is_initialized and method ~= "init" then
    M.init_project()
  end

  local request = {
    jsonrpc = "2.0",
    method = method,
    params = params or {}
  }
  
  if not is_notification then
    request.id = vim.fn.strftime("%Y%m%d%H%M%S") .. tostring(math.random(1000, 9999))
  end
  
  local json = vim.json.encode(request)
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
