local snore = require("snore")

describe("snore.nvim UI integrity", function()
  before_each(function()
    snore.setup()
    snore.apply_default_keymaps()
  end)

  it("actually opens a visible modal on toggle", function()
    -- Get window count before
    local wins_before = #vim.api.nvim_list_wins()
    
    vim.cmd("SnoreToggle")
    
    -- Verify a new window exists
    local wins_after = vim.api.nvim_list_wins()
    assert.are.equals(wins_before + 1, #wins_after, "A new window should have been opened")
    
    -- Verify it is a floating window
    local win = wins_after[#wins_after]
    local config = vim.api.nvim_win_get_config(win)
    assert.are_not.equals("", config.relative, "The window should be floating (relative to editor)")
    
    -- Verify content
    local buf = vim.api.nvim_win_get_buf(win)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, 1, false)
    assert.are.equals("", lines[1], "The modal should be empty initially")
    
    -- Verify read-only status
    local modifiable = vim.api.nvim_buf_get_option(buf, "modifiable")
    assert.is_false(modifiable, "The history modal must be read-only")
    
    -- Close it
    vim.cmd("SnoreToggle")
    assert.are.equals(wins_before, #vim.api.nvim_list_wins(), "The window should have been closed")
  end)

  it("renders server-side text correctly", function()
    vim.cmd("SnoreToggle")
    local win = vim.api.nvim_get_current_win()
    local buf = vim.api.nvim_win_get_buf(win)
    
    -- Programmatically trigger a render (simulating server notification)
    require("snore.ui").render("Hello from Server", false)
    
    local lines = vim.api.nvim_buf_get_lines(buf, 0, 1, false)
    assert.are.equals("Hello from Server", lines[1], "The UI should reflect the rendered text")
    
    -- Verify it remains read-only after rendering
    assert.is_false(vim.api.nvim_buf_get_option(buf, "modifiable"), "Modal must remain read-only after render")
  end)
end)
