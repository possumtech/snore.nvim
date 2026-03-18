rockspec_format = "3.0"
package = "rummy.nvim"
version = "0.1.0-1"
source = {
   url = "git://github.com/username/rummy.nvim"
}
description = {
   summary = "Neovim interface for the RUMMY agent service",
   detailed = [[
      A best-practices Neovim plugin that interacts with the RUMMY WebSocket agent service.
      Offloads heavy-lifting to RUMMY while providing lean editor integration.
   ]],
   homepage = "https://github.com/username/rummy.nvim",
   license = "MIT"
}
dependencies = {
   "lua >= 5.1",
   "lua-websockets"
}
build = {
   type = "builtin",
   modules = {
      ["rummy.init"] = "lua/rummy/init.lua",
      ["rummy.client"] = "lua/rummy/client.lua",
      ["rummy.commands"] = "lua/rummy/commands.lua",
      ["rummy.keymaps"] = "lua/rummy/keymaps.lua",
      ["rummy.ui"] = "lua/rummy/ui.lua",
      ["rummy.diff"] = "lua/rummy/diff.lua",
      ["rummy.context"] = "lua/rummy/context.lua",
      ["rummy.background_client"] = "lua/rummy/background_client.lua"
   }
}
