local M = {}

M.setup = function(opts)
  opts = opts or {}
  -- Register commands (these should always be available)
  require("snore.commands").setup()
  require("snore.ui").setup()
end

M.apply_default_keymaps = function()
  require("snore.keymaps").setup()
end

return M
