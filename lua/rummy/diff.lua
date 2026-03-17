local M = {}
local client = require("rummy.client")

M.accept = function()
  client.send_async("diff/accept", {}, true)
end

M.reject = function()
  client.send_async("diff/reject", {}, true)
end

M.next = function()
  client.send_async("diff/next", {}, true)
end

M.prev = function()
  client.send_async("diff/prev", {}, true)
end

return M
