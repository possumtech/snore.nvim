local selection = require("rummy.selection")
local client = require("rummy.client")

describe("rummy.selection", function()
  local bufnr

  before_each(function()
    client.init_project()
    bufnr = vim.api.nvim_create_buf(false, true)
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

  it("captures characterwise selection (v) as JSON", function()
    vim.fn.setpos("'<", {0, 1, 3, 0})
    vim.fn.setpos("'>", {0, 1, 6, 0})

    local result = selection.get_selection(nil, nil, "v")
    assert.is_not_nil(result)
    local sel = vim.json.decode(result)
    assert.are.equals("test_file.lua", sel.file)
    assert.are.equals(1, sel.first_row)
    assert.are.equals(3, sel.first_col)
    assert.are.equals(6, sel.final_col)
    assert.is_not_nil(sel.text:match("ne o"))
  end)

  it("captures linewise selection (V) as JSON", function()
    vim.fn.setpos("'<", {0, 1, 1, 0})
    vim.fn.setpos("'>", {0, 1, 8, 0})

    local result = selection.get_selection(nil, nil, "V")
    assert.is_not_nil(result)
    local sel = vim.json.decode(result)
    assert.are.equals("test_file.lua", sel.file)
    assert.is_not_nil(sel.text:match("line one"))
  end)

  it("captures blockwise selection (<C-V>) as JSON", function()
    vim.fn.setpos("'<", {0, 1, 3, 0})
    vim.fn.setpos("'>", {0, 2, 4, 0})

    local result = selection.get_selection(nil, nil, "\22")
    assert.is_not_nil(result)
    local sel = vim.json.decode(result)
    assert.are.equals("test_file.lua", sel.file)
    assert.is_not_nil(sel.text:match("ne\nne"))
  end)

  it("sets modified flag and omits row/col if buffer is modified", function()
    local fname = vim.fn.getcwd() .. "/modified_test.lua"
    local f = io.open(fname, "w")
    f:write("original line\n")
    f:close()

    local b = vim.fn.bufadd(fname)
    vim.fn.bufload(b)
    vim.api.nvim_set_current_buf(b)
    vim.api.nvim_buf_set_lines(b, 0, 1, false, {"modified line"})
    assert.is_true(vim.bo.modified)

    vim.fn.setpos("'<", {0, 1, 1, 0})
    vim.fn.setpos("'>", {0, 1, 8, 0})

    local result = selection.get_selection(nil, nil, "v")
    assert.is_not_nil(result)
    local sel = vim.json.decode(result)
    assert.is_true(sel.modified)
    assert.is_nil(sel.first_row)
    assert.is_nil(sel.first_col)

    vim.api.nvim_buf_delete(b, { force = true })
    os.remove(fname)
  end)
end)
