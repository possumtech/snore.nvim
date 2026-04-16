local M = {}

M.setup = function(opts)
  local cfg = require("rummy.config")
  cfg.setup(opts)
  require("rummy.commands").setup()
  require("rummy.run_tab").setup()
  require("rummy.stream").setup()
  require("rummy.statusline").setup_highlights()
  require("rummy.hud").setup_highlights()

  -- Persona and skills are per-run in v2.
  -- Auto-load is deferred to first run creation.
  -- Config values (persona, skills) are read by commands when a run starts.
end

M.apply_default_keymaps = function()
  require("rummy.keymaps").setup()
end

M.statusline = require("rummy.statusline").text

return M
