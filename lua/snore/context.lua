local M = {}
local client = require("snore.client")

M.add_active = function(file)
  client.send_async("context/add", { path = file, type = "active" }, true)
end

M.add_readonly = function(file)
  client.send_async("context/add", { path = file, type = "readonly" }, true)
end

M.add_ignore = function(file)
  client.send_async("context/add", { path = file, type = "ignore" }, true)
end

M.tree = function()
  client.send_async("context/tree", { scope = "active" }, true)
end

M.full_tree = function()
  client.send_async("context/tree", { scope = "full" }, true)
end

return M
