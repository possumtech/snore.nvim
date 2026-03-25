local M = {}

M.setup = function(opts)
  require("rummy.config").setup(opts)
  require("rummy.storage").clear_project()
  require("rummy.commands").setup()
  require("rummy.ui").setup()
  require("rummy.statusline").setup_highlights()
end

M.apply_default_keymaps = function()
  require("rummy.keymaps").setup()
end

M.statusline = require("rummy.statusline").text

return M
