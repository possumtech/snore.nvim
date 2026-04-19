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

  -- Log paths
  vim.health.info("Client log: " .. cfg.get("log_path"))
  vim.health.info("Background log: " .. cfg.get("background_log_path"))

  -- Server connectivity
  local handle = vim.loop.new_tcp()
  local connected = false
  handle:connect(host, port, function(err)
    if not err then connected = true end
    handle:close()
  end)
  vim.wait(1000, function() return not handle:is_active() end, 50)
  if connected then
    vim.health.ok("Server reachable at " .. host .. ":" .. tostring(port))
  else
    vim.health.warn("Server not reachable at " .. host .. ":" .. tostring(port), {
      "Start the Rummy server: rummy",
    })
  end

  -- Client state — buffer-per-run means "active run" depends on where
  -- the user's cursor is. Report the current buffer's run, if any.
  local client = require("rummy.client")
  local run = require("rummy.run_tab").current_alias() or vim.b.rummy_run
  if not run then
    local name = vim.api.nvim_buf_get_name(0)
    run = name:match("^rummy://input/(.+)$")
  end
  if run then
    vim.health.ok("This buffer's run: " .. run)
  elseif client.has_interacted() then
    vim.health.ok("Client initialized; this buffer has no run association")
  else
    vim.health.info("Client not yet initialized")
  end
end

return M
