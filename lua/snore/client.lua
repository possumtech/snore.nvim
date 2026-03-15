local M = {}
local client_instance = nil

local function create_client()
  local ok, socket = pcall(require, "socket")
  if not ok then
    vim.notify("SNORE: luasocket not found.", vim.log.levels.ERROR)
    return nil
  end

  local ok_ws, sync = pcall(require, "websocket.sync")
  if not ok_ws then
    vim.notify("SNORE: lua-websockets (sync) not found.", vim.log.levels.ERROR)
    return nil
  end

  local ws = sync.extend({
    sock_send = function(self, data)
      return self.sock:send(data)
    end,
    sock_receive = function(self, pattern)
      return self.sock:receive(pattern)
    end,
    sock_close = function(self)
      return self.sock:close()
    end,
    sock_connect = function(self, host, port)
      self.sock = socket.tcp()
      if self.timeout then
        self.sock:settimeout(self.timeout)
      end
      return self.sock:connect(host, port)
    end,
    timeout = 5,
  })

  local ok_conn, err = pcall(function()
    -- Attempt connection to 127.0.0.1
    local conn_ok, conn_err = ws:connect("ws://127.0.0.1:3045")
    if not conn_ok then
      -- Fallback to localhost (which might be ::1)
      conn_ok, conn_err = ws:connect("ws://localhost:3045")
    end
    if not conn_ok then error(conn_err or "Unknown connection error") end
    return true
  end)

  if not ok_conn then
    return nil, err
  end
  return ws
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
      vim.notify("SNORE: Service at port 3045 is unreachable: " .. tostring(err) .. ". This is a SNORE service failure.", vim.log.levels.ERROR)
      return
    end
    
    local timer = vim.uv.new_timer()
    timer:start(0, 100, function()
      if client_instance then
        local socket = require("socket")
        -- Ensure socket is still valid before select
        local r, _, _ = socket.select({ client_instance.sock }, nil, 0)
        if r and r[1] then
          local msg, opcode, was_clean, code, reason = client_instance:receive()
          if msg then
            handle_message(msg)
          elseif not msg and was_clean ~= nil then
            client_instance = nil
            timer:stop()
            timer:close()
            vim.schedule(function()
              vim.notify("SNORE: Connection closed by service. Please resolve in the SNORE project.", vim.log.levels.ERROR)
            end)
          end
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
