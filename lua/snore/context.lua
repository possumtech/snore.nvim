local M = {}
local client = require("snore.client")

M.add_active = function(file)
  client.send_async({ action = "context_active", file = file })
end

M.add_readonly = function(file)
  client.send_async({ action = "context_readonly", file = file })
end

M.add_ignore = function(file)
  client.send_async({ action = "context_ignore", file = file })
end

M.tree = function()
  client.send_async({ action = "context_tree" })
end

M.full_tree = function()
  client.send_async({ action = "context_full_tree" })
end

return M
