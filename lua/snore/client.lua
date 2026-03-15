local M = {}
local client_instance = nil

local function create_client()
  local ok, websocket = pcall(require, "websocket")
  if not ok then
    vim.notify("SNORE: lua-websockets not found. Please ensure it is installed.", vim.log.levels.ERROR)
    return nil
  end

  local client = websocket.client.sync()
  local ok_conn, err = pcall(function()
    local conn_ok, conn_err = client:connect("ws://localhost:3045")
    if not conn_ok then error(conn_err) end
  end)

  if not ok_conn then
    return nil, err
  end
  return client
end

local function handle_message(msg)
  if not msg then return end
  local ok, payload = pcall(vim.fn.json_decode, msg)
  if not ok then return end

  vim.schedule(function()
    if payload.event == "display" then
      require("snore.ui").display(payload.payload.text)
    elseif payload.event == "notify" then
      vim.notify("SNORE: " .. tostring(payload.payload.text), payload.payload.level or vim.log.levels.INFO)
    end
  end)
end

M.send = function(payload)
  if not client_instance then
    local err
    client_instance, err = create_client()
    if not client_instance then
      vim.notify("SNORE: Service at port 3045 is unreachable. This is a SNORE service failure.", vim.log.levels.ERROR)
      return
    end
    
    local timer = vim.uv.new_timer()
    timer:start(0, 100, function()
      if client_instance then
        local msg, opcode, close_code, reason = client_instance:receive(0)
        if msg then
          handle_message(msg)
        elseif opcode == "close" or close_code then
          client_instance = nil
          timer:stop()
          timer:close()
          vim.schedule(function()
            vim.notify("SNORE: Connection closed by service. Please resolve in the SNORE project.", vim.log.levels.ERROR)
          end)
        end
      else
        timer:stop()
        timer:close()
      end
    end)
  end

  local request = {
    id = vim.fn.strftime("%Y%m%d%H%M%S") .. tostring(math.random(1000, 9999)),
    action = payload.action,
    payload = payload
  }
  
  local json = vim.fn.json_encode(request)
  local ok, err = pcall(function() client_instance:send(json) end)
  if not ok then
    client_instance = nil
    vim.notify("SNORE: Connection lost. This is a SNORE service failure.", vim.log.levels.ERROR)
  end
end

M.send_async = function(payload)
  vim.schedule(function()
    M.send(payload)
  end)
end

return M
