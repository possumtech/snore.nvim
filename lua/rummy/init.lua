local M = {}

M.setup = function(opts)
  opts = opts or {}
  -- Register commands (these should always be available)
  require("rummy.commands").setup()
  require("rummy.ui").setup()
  require("rummy.events").setup()
end

M.apply_default_keymaps = function()
  require("rummy.keymaps").setup()
end

return M
