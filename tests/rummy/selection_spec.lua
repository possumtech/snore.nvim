local selection = require("rummy.selection")
local client = require("rummy.client")

describe("rummy.selection", function()
  local bufnr

  before_each(function()
    client.init_project()
    bufnr = vim.api.nvim_create_buf(false, true)
    -- Use a path known to be in the project for testing
    vim.api.nvim_buf_set_name(bufnr, vim.fn.getcwd() .. "/test_file.lua")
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
    -- Select "ne o" from "line one"
    vim.fn.setpos("'<", {0, 1, 3, 0})
    vim.fn.setpos("'>", {0, 1, 6, 0})
    
    local result = selection.get_selection(nil, nil, "v")
    assert.is_not_nil(result)
    assert.are.equals("test_file.lua", result:match('file="([^"]+)"'))
    assert.is_not_nil(result:match('first_row="1"'))
    assert.is_not_nil(result:match('first_col="3"'))
    assert.is_not_nil(result:match('final_col="6"'))
    assert.is_not_nil(result:match("ne o"))
  end)

  it("captures linewise selection (V)", function()
    vim.fn.setpos("'<", {0, 1, 1, 0})
    vim.fn.setpos("'>", {0, 1, 8, 0})

    local result = selection.get_selection(nil, nil, "V")
    assert.is_not_nil(result)
    assert.are.equals("test_file.lua", result:match('file="([^"]+)"'))
    assert.is_not_nil(result:match("line one"))
  end)

  it("captures blockwise selection (<C-V>)", function()
    -- Select "ne" and "ne" from lines 1 and 2
    vim.fn.setpos("'<", {0, 1, 3, 0})
    vim.fn.setpos("'>", {0, 2, 4, 0})

    local result = selection.get_selection(nil, nil, "\22")
    assert.is_not_nil(result)
    assert.are.equals("test_file.lua", result:match('file="([^"]+)"'))
    -- Block selection should concatenate the parts
    assert.is_not_nil(result:match("ne\nne"))
  end)

  it("omits row/col if buffer is modified", function()
    -- Use a real file to ensure modified works as expected
    local fname = vim.fn.getcwd() .. "/modified_test.lua"
    local f = io.open(fname, "w")
    f:write("original line\n")
    f:close()
    
    local b = vim.fn.bufadd(fname)
    vim.fn.bufload(b)
    vim.api.nvim_set_current_buf(b)
    
    -- Modify it
    vim.api.nvim_buf_set_lines(b, 0, 1, false, {"modified line"})
    assert.is_true(vim.bo.modified, "Buffer should be modified")
    
    vim.fn.setpos("'<", {0, 1, 1, 0})
    vim.fn.setpos("'>", {0, 1, 8, 0})

    local result = selection.get_selection(nil, nil, "v")
    assert.is_not_nil(result)
    assert.are.equals("true", result:match('modified="([^"]+)"'))
    assert.is_nil(result:match('first_row'))
    assert.is_nil(result:match('first_col'))
    
    -- Cleanup
    vim.api.nvim_buf_delete(b, { force = true })
    os.remove(fname)
  end)
end)
