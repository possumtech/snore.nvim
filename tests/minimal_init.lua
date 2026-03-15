vim.cmd([[set runtimepath+=.]])

local function ensure_plenary()
    local plenary_dir = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
    if not vim.loop.fs_stat(plenary_dir) then
        print("Downloading plenary.nvim...")
        vim.fn.system({
            "git",
            "clone",
            "https://github.com/nvim-lua/plenary.nvim",
            plenary_dir,
        })
    end
    vim.opt.rtp:append(plenary_dir)
end

ensure_plenary()

-- Ensure luarocks package path is appended so lua-websockets is available
-- We try to use luarocks path if available
local ok, luarocks_path_env = pcall(function()
  return vim.fn.system("luarocks path --lr-path"):gsub("\n", "")
end)
if ok and luarocks_path_env ~= "" then
  package.path = package.path .. ";" .. luarocks_path_env
end

local ok_c, luarocks_cpath_env = pcall(function()
  return vim.fn.system("luarocks path --lr-cpath"):gsub("\n", "")
end)
if ok_c and luarocks_cpath_env ~= "" then
  package.cpath = package.cpath .. ";" .. luarocks_cpath_env
end

-- Load the plugin
require("snore").setup()
