rockspec_format = "3.0"
package = "rummy.nvim"
version = "0.2.0-1"
source = {
   url = "git://github.com/possumtech/rummy.nvim",
   tag = "v0.2.0",
}
description = {
   summary = "Neovim client for the Rummy AI agent service",
   detailed = [[
      A thin, vim-native Neovim client for the Rummy AI agent service.
      Multi-model code synthesis with vimdiff resolution, multi-run sessions,
      real-time statusline, and file visibility controls over JSON-RPC 2.0.
   ]],
   homepage = "https://github.com/possumtech/rummy.nvim",
   license = "MIT",
}
dependencies = {
   "lua >= 5.1",
}
build = {
   type = "builtin",
   modules = {
      ["rummy"] = "lua/rummy/init.lua",
      ["rummy.config"] = "lua/rummy/config.lua",
      ["rummy.state"] = "lua/rummy/state.lua",
      ["rummy.transport"] = "lua/rummy/transport.lua",
      ["rummy.dispatch"] = "lua/rummy/dispatch.lua",
      ["rummy.client"] = "lua/rummy/client.lua",
      ["rummy.commands"] = "lua/rummy/commands.lua",
      ["rummy.keymaps"] = "lua/rummy/keymaps.lua",
      ["rummy.resolve"] = "lua/rummy/resolve.lua",
      ["rummy.run_tab"] = "lua/rummy/run_tab.lua",
      ["rummy.input"] = "lua/rummy/input.lua",
      ["rummy.stream"] = "lua/rummy/stream.lua",
      ["rummy.diff"] = "lua/rummy/diff.lua",
      ["rummy.patch"] = "lua/rummy/patch.lua",
      ["rummy.hud"] = "lua/rummy/hud.lua",
      ["rummy.statusline"] = "lua/rummy/statusline.lua",
      ["rummy.selection"] = "lua/rummy/selection.lua",
      ["rummy.health"] = "lua/rummy/health.lua",
      ["rummy.background_client"] = "lua/rummy/background_client.lua",
   },
   copy_directories = {
      "doc",
   },
}
