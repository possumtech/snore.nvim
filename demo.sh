#!/usr/bin/env bash
set -e

# Setup isolated XDG paths for testing
export XDG_CONFIG_HOME="/tmp/snore-nvim-demo/config"
export XDG_DATA_HOME="/tmp/snore-nvim-demo/data"
export XDG_STATE_HOME="/tmp/snore-nvim-demo/state"
export XDG_CACHE_HOME="/tmp/snore-nvim-demo/cache"

mkdir -p "$XDG_CONFIG_HOME/nvim"
mkdir -p "$XDG_DATA_HOME/luarocks"

# Ensure dependencies are installed via Luarocks in this isolated environment
echo "--- Installing dependencies from rockspec ---"
luarocks --tree "$XDG_DATA_HOME/luarocks" install snore.nvim-0.1.0-1.rockspec --only-deps

# Add the local luarocks tree to the package paths
# We use the output of luarocks path to ensure correctness
eval "$(luarocks --tree "$XDG_DATA_HOME/luarocks" path)"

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
  {
    "snore",
    dir = vim.fn.getcwd(),
    dependencies = {
      "nvim-lua/plenary.nvim",
    },
    config = function()
      vim.opt.termguicolors = true
      require("snore").setup()
      require("snore").apply_default_keymaps()
    end,
  }
})
EOF

echo "--- Launching Neovim ---"
nvim
