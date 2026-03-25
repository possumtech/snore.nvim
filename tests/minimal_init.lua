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

-- More robust path discovery
local function setup_luarocks()
    local paths = vim.fn.systemlist("luarocks path")
    for _, line in ipairs(paths) do
        local path = line:match("^export LUA_PATH='(.*)'$")
        if path then
            package.path = path .. ";" .. package.path
        end
        local cpath = line:match("^export LUA_CPATH='(.*)'$")
        if cpath then
            package.cpath = cpath .. ";" .. package.cpath
        end
    end
end

setup_luarocks()

-- Load the plugin (port 3045 = dev server)
require("rummy").setup({ port = 3045 })
require("rummy").apply_default_keymaps()
