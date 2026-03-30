rockspec_format = "3.0"
package = "rummy.nvim"
version = "0.1.0-1"
source = {
   url = "git://github.com/possumtech/rummy.nvim"
}
description = {
   summary = "Neovim client for the Rummy AI agent service",
   detailed = [[
      A thin, vim-native Neovim client for the Rummy AI agent service.
      Provides vimdiff resolution, multi-run sessions, statusline integration,
      and file visibility controls over JSON-RPC 2.0.
   ]],
   homepage = "https://github.com/possumtech/rummy.nvim",
   license = "MIT"
}
dependencies = {
   "lua >= 5.1",
}
build = {
   type = "builtin",
   modules = {
      ["rummy"] = "lua/rummy/init.lua",
      ["rummy.config"] = "lua/rummy/config.lua",
      ["rummy.client"] = "lua/rummy/client.lua",
      ["rummy.commands"] = "lua/rummy/commands.lua",
      ["rummy.keymaps"] = "lua/rummy/keymaps.lua",
      ["rummy.ui"] = "lua/rummy/ui.lua",
      ["rummy.diff"] = "lua/rummy/diff.lua",
      ["rummy.patch"] = "lua/rummy/patch.lua",
      ["rummy.hud"] = "lua/rummy/hud.lua",
      ["rummy.statusline"] = "lua/rummy/statusline.lua",
      ["rummy.selection"] = "lua/rummy/selection.lua",
      ["rummy.health"] = "lua/rummy/health.lua",
      ["rummy.wizard"] = "lua/rummy/magic.lua",
      ["rummy.background_client"] = "lua/rummy/background_client.lua",
   }
}
