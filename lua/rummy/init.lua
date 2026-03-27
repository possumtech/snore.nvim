local M = {}

M.setup = function(opts)
  local cfg = require("rummy.config")
  cfg.setup(opts)
  require("rummy.storage").clear_project()
  require("rummy.commands").setup()
  require("rummy.ui").setup()
  require("rummy.statusline").setup_highlights()
  require("rummy.hud").setup_highlights()

  -- Auto-load persona from config
  local persona_name = cfg.get("persona")
  if persona_name then
    local path = cfg.get("persona_dir") .. "/" .. persona_name .. ".md"
    if vim.fn.filereadable(path) == 1 then
      local content = table.concat(vim.fn.readfile(path), "\n")
      local client = require("rummy.client")
      client.send("persona", { text = content })
      client.set_persona_name(persona_name)
    end
  end

  -- Auto-load skills from config
  local skill_names = cfg.get("skills")
  if skill_names and #skill_names > 0 then
    local skill_dir = cfg.get("skill_dir")
    local client = require("rummy.client")
    for _, name in ipairs(skill_names) do
      local path = skill_dir .. "/" .. name .. ".md"
      if vim.fn.filereadable(path) == 1 then
        local content = table.concat(vim.fn.readfile(path), "\n")
        client.send("skill/add", { name = name, text = content })
        client.set_skill_active(name, true)
      end
    end
  end
end

M.apply_default_keymaps = function()
  require("rummy.keymaps").setup()
end

M.statusline = require("rummy.statusline").text

return M
