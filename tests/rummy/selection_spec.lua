local selection = require("rummy.selection")

describe("rummy.selection", function()
  local bufnr

  before_each(function()
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
      "line one",
      "line two",
      "line three"
    })
    vim.api.nvim_set_current_buf(bufnr)
  end)

  after_each(function()
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end)

  it("captures characterwise selection (v)", function()
    -- Select "ne on" from "line one"
    vim.api.nvim_win_set_cursor(0, {1, 2})
    vim.cmd("normal! vll") -- select 'ne '
    -- In headless tests, we often need to manually set marks to simulate visual mode
    vim.fn.setpos("'<", {0, 1, 3, 0})
    vim.fn.setpos("'>", {0, 1, 6, 0})
    vim.fn.mode = function() return "v" end

    local result = selection.get_selection()
    assert.is_not_nil(result)
    assert.is_not_nil(result:match('first_row="1"'))
    assert.is_not_nil(result:match('first_col="3"'))
    assert.is_not_nil(result:match('final_col="6"'))
    assert.is_not_nil(result:match("ne o"))
  end)

  it("captures linewise selection (V)", function()
    vim.api.nvim_win_set_cursor(0, {1, 0})
    vim.cmd("normal! V")
    vim.fn.setpos("'<", {0, 1, 1, 0})
    vim.fn.setpos("'>", {0, 1, 8, 0})
    vim.fn.mode = function() return "V" end

    local result = selection.get_selection()
    assert.is_not_nil(result)
    assert.is_not_nil(result:match("line one"))
  end)

  it("captures blockwise selection (<C-V>)", function()
    -- Select "ne" and "ne" from lines 1 and 2
    vim.fn.setpos("'<", {0, 1, 3, 0})
    vim.fn.setpos("'>", {0, 2, 4, 0})
    vim.fn.mode = function() return "\22" end

    local result = selection.get_selection()
    assert.is_not_nil(result)
    -- Block selection should concatenate the parts
    assert.is_not_nil(result:match("ne\nne"))
  end)
end)
