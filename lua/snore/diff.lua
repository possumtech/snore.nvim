local M = {}
local client = require("snore.client")

M.accept = function()
  client.send_async({ action = "accept_diff" })
end

M.reject = function()
  client.send_async({ action = "reject_diff" })
end

M.next = function()
  client.send_async({ action = "next_diff" })
end

M.prev = function()
  client.send_async({ action = "prev_diff" })
end

return M
