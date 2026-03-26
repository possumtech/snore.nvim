local M = {}

local defaults = {
  host = "127.0.0.1",
  port = 3044,
  log_path = "/tmp/rummy_client.log",
  background_log_path = "/tmp/rummy_background.log",
  persona_dir = vim.fn.expand("~/.rummy/personas"),
  skill_dir = vim.fn.expand("~/.rummy/skills"),
  persona = nil,
  skills = {},
}

local config = vim.deepcopy(defaults)

M.setup = function(opts)
  config = vim.tbl_extend("force", vim.deepcopy(defaults), opts or {})
end

M.get = function(key)
  return config[key]
end

return M
