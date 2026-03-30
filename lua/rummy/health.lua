local M = {}

M.check = function()
  vim.health.start("rummy.nvim")

  -- Neovim version
  if vim.fn.has("nvim-0.10") == 1 then
    vim.health.ok("Neovim >= 0.10")
  else
    vim.health.error("Neovim >= 0.10 required", { "Update Neovim to 0.10 or later" })
  end

  -- plenary.nvim
  local has_plenary = pcall(require, "plenary")
  if has_plenary then
    vim.health.ok("plenary.nvim installed")
  else
    vim.health.error("plenary.nvim not found", { "Install nvim-lua/plenary.nvim" })
  end

  -- Configuration
  local cfg = require("rummy.config")
  local host = cfg.get("host") or "127.0.0.1"
  local port = cfg.get("port") or 3044
  vim.health.info("Server target: " .. host .. ":" .. tostring(port))

  -- Server connectivity
  local handle = vim.loop.new_tcp()
  local connected = false
  handle:connect(host, port, function(err)
    if not err then connected = true end
    handle:close()
  end)
  -- Give the async connect a moment
  vim.wait(1000, function() return not handle:is_active() end, 50)
  if connected then
    vim.health.ok("Server reachable at " .. host .. ":" .. tostring(port))
  else
    vim.health.warn("Server not reachable at " .. host .. ":" .. tostring(port), {
      "Start the Rummy server: https://github.com/possumtech/rummy",
    })
  end

  -- Background process
  local client = require("rummy.client")
  if client.has_interacted() then
    vim.health.ok("Client has been initialized")
  else
    vim.health.info("Client not yet initialized (no interactions)")
  end

  -- Persona directory
  local persona_dir = vim.fn.expand(cfg.get("persona_dir") or "~/.rummy/personas")
  if vim.fn.isdirectory(persona_dir) == 1 then
    local files = vim.fn.glob(persona_dir .. "/*.md", false, true)
    vim.health.ok("Persona directory: " .. persona_dir .. " (" .. #files .. " personas)")
  else
    vim.health.info("Persona directory not found: " .. persona_dir)
  end

  -- Skill directory
  local skill_dir = vim.fn.expand(cfg.get("skill_dir") or "~/.rummy/skills")
  if vim.fn.isdirectory(skill_dir) == 1 then
    local files = vim.fn.glob(skill_dir .. "/*.md", false, true)
    vim.health.ok("Skill directory: " .. skill_dir .. " (" .. #files .. " skills)")
  else
    vim.health.info("Skill directory not found: " .. skill_dir)
  end
end

return M
