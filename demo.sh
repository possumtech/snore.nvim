#!/usr/bin/env bash
set -e

# Setup isolated XDG paths for testing
export XDG_CONFIG_HOME="/tmp/rummy-nvim-demo/config"
export XDG_DATA_HOME="/tmp/rummy-nvim-demo/data"
export XDG_STATE_HOME="/tmp/rummy-nvim-demo/state"
export XDG_CACHE_HOME="/tmp/rummy-nvim-demo/cache"

mkdir -p "$XDG_CONFIG_HOME/nvim"

# Wipe previous logs and lua cache
rm -f /tmp/rummy_client.log /tmp/rummy_background.log
rm -rf "$XDG_CACHE_HOME/nvim/luac"

# We no longer need to manually install luarocks or dependencies here.
# lazy.nvim v11+ will handle this automatically using hererocks and the local .rockspec.

cat << 'EOF' > "$XDG_CONFIG_HOME/nvim/init.lua"
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.loop.fs_stat(lazypath) then
  vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable",
    lazypath,
  })
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
  spec = {
    {
      "rummy",
      dir = vim.fn.getcwd(),
      -- lazy.nvim v11+ automatically detects the .rockspec and installs dependencies.
      config = function()
        vim.opt.termguicolors = true
        require("rummy").setup({ port = 3045 })
        require("rummy").apply_default_keymaps()
        vim.opt.statusline = "%f %m %=%{%v:lua.require('rummy.statusline').native()%}"
      end,
    },
    { "nvim-lua/plenary.nvim" },
  },
  rocks = {
    hererocks = true, -- Enable automatic luarocks installation via hererocks
  },
})
EOF

echo "--- Launching Neovim (lazy.nvim will bootstrap dependencies) ---"
nvim
