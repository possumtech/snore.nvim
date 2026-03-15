-- Background script run via nvim --headless
-- Uses Neovim's native vim.loop (libuv) for robust TCP/WebSocket
-- Communicates via JSON-RPC 2.0

local log_file = io.open("/tmp/snore_background.log", "a")
local function log(msg)
  if log_file then
    log_file:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n")
    log_file:flush()
  end
end

log("Background client starting (libuv queue mode)...")

local uv = vim.loop
local tcp = nil
local is_connected = false
local handshake_done = false
local out_queue = {}

local function send_frame(data)
  if not tcp or not is_connected then return end
  local len = #data
  local head = string.char(0x81)
  if len <= 125 then
    head = head .. string.char(len + 128)
  elseif len <= 65535 then
    head = head .. string.char(126 + 128, math.floor(len/256), len%256)
  end

  local mask = { math.random(0, 255), math.random(0, 255), math.random(0, 255), math.random(0, 255) }
  head = head .. string.char(unpack(mask))

  local masked = {}
  for i = 1, #data do
    masked[i] = string.char(bit.bxor(data:byte(i), mask[(i-1) % 4 + 1]))
  end

  tcp:write(head .. table.concat(masked))
end

local function flush_queue()
  log("Flushing queue: " .. #out_queue .. " items")
  while #out_queue > 0 do
    local item = table.remove(out_queue, 1)
    send_frame(item)
  end
end

local function connect()
  if tcp then return end
  tcp = uv.new_tcp()
  log("Connecting to 127.0.0.1:3045...")
  
  tcp:connect("127.0.0.1", 3045, function(err)
    if err then
      log("Connect error: " .. err)
      tcp:close()
      tcp = nil
      return
    end

    log("Connected. Sending handshake...")
    -- Standard static key for testing
    local key = "dGhlIHNhbXBsZSBub25jZQ=="
    local handshake = "GET / HTTP/1.1\r\n" ..
                      "Host: 127.0.0.1\r\n" ..
                      "Upgrade: websocket\r\n" ..
                      "Connection: Upgrade\r\n" ..
                      "Sec-WebSocket-Key: " .. key .. "\r\n" ..
                      "Sec-WebSocket-Version: 13\r\n\r\n"

    tcp:write(handshake)
    is_connected = true

    tcp:read_start(function(read_err, data)
      if read_err or not data then
        log("Read error or closed: " .. (read_err or "EOF"))
        is_connected = false
        handshake_done = false
        tcp:close()
        tcp = nil
        return
      end

      if not handshake_done then
        log("Received handshake response")
        if data:match("101 Switching Protocols") then
          log("Handshake accepted")
          handshake_done = true
          flush_queue()
        else
          log("Handshake REJECTED:\n" .. data)
        end
        return
      end

      -- Minimal forwarder
      log("Message from server: " .. data)
      -- Find start of JSON
      local start_idx = data:find("{")
      if start_idx then
        local msg = data:sub(start_idx)
        io.stdout:write(msg .. "\n")
        io.stdout:flush()
      end
    end)
  end)
end

local stdin = uv.new_pipe(false)
stdin:open(0)
stdin:read_start(function(err, data)
  if err or not data then os.exit(0) end
  for line in data:gmatch("[^\r\n]+") do
    log("From Nvim: " .. line)
    if not handshake_done then
      table.insert(out_queue, line)
      if not is_connected then
        connect()
      end
    else
      send_frame(line)
    end
  end
end)

uv.run()
