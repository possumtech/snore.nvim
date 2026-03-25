describe("RummyFoldExpr", function()
  local bufnr

  before_each(function()
    -- Ensure the global function is defined
    require("rummy.ui")
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(bufnr)
  end)

  after_each(function()
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end)

  local function set_lines_and_fold(lines)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
    local results = {}
    for i = 1, #lines do
      results[i] = _G.RummyFoldExpr(i)
    end
    return results
  end

  it("returns >1 for turn headers", function()
    local results = set_lines_and_fold({ "── Turn 0 ──" })
    assert.are.equal(">1", results[1])
  end)

  it("returns >2 for section headers", function()
    local results = set_lines_and_fold({ "─── ASK ───" })
    assert.are.equal(">2", results[1])
  end)

  it("returns >3 for packet subsections", function()
    local results = set_lines_and_fold({ "──── SYSTEM ────" })
    assert.are.equal(">3", results[1])
  end)

  it("returns = for content lines", function()
    local results = set_lines_and_fold({ "some normal text" })
    assert.are.equal("=", results[1])
  end)

  it("returns = for blank lines", function()
    local results = set_lines_and_fold({ "" })
    assert.are.equal("=", results[1])
  end)

  it("does not match markdown headers", function()
    local results = set_lines_and_fold({
      "## This is markdown",
      "### Also markdown",
    })
    assert.are.equal("=", results[1])
    assert.are.equal("=", results[2])
  end)
end)
