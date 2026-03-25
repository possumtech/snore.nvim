local M = {}

M.setup = function(opts)
  require("rummy.config").setup(opts)
  require("rummy.commands").setup()
  require("rummy.ui").setup()
  require("rummy.events").setup()
end

M.apply_default_keymaps = function()
  require("rummy.keymaps").setup()
end

return M
