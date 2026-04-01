local rummy = require("rummy")
local ui = require("rummy.ui")
local h = require("tests.rummy.helpers")

describe("rummy.nvim ui/run rendering", function()
  before_each(function()
    rummy.setup()
  end)

  it("renders run header with correct extmarks", function()
    vim.cmd("RummyToggle")

    ui.render_run_detail(h.make_detail({
      run = "run-123",
      turn = 2,
      status = "completed",
      last_summary = "Assistant response",
    }))
    local bufnr = vim.fn.bufnr("Rummy History")

    -- Header present
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("── run%-123 → Turn 2: completed ──"), "Run header missing")

    -- Summary content present
    assert.is_not_nil(text:match("Assistant response"), "Summary missing")

    -- Foldmethod is expr
    local win = vim.fn.getwininfo(vim.fn.bufwinid(bufnr))[1].winid
    local foldmethod = vim.api.nvim_get_option_value("foldmethod", { win = win })
    assert.are.equals("expr", foldmethod)

    -- RummyRunHeader extmark exists
    local extmarks = vim.api.nvim_buf_get_extmarks(bufnr, -1, 0, -1, { details = true })
    local found = false
    for _, em in ipairs(extmarks) do
      if em[4].line_hl_group == "RummyRunHeader" then found = true end
    end
    assert.is_true(found, "RummyRunHeader extmark missing")
  end)

  it("replaces content on re-render", function()
    vim.cmd("RummyToggle")

    ui.render_run_detail(h.make_detail({ run = "run-a", last_summary = "First" }))
    ui.render_run_detail(h.make_detail({ run = "run-b", last_summary = "Second" }))

    local text = h.get_buffer_text()
    assert.is_nil(text:match("run%-a"), "Old run should be replaced")
    assert.is_not_nil(text:match("run%-b"), "New run header missing")
    assert.is_not_nil(text:match("Second"), "New summary missing")
  end)

  it("does not crash when rendering without the modal open", function()
    assert.has_no.errors(function()
      ui.render_run_detail(h.make_detail({ run = "run-no-modal", last_summary = "Done" }))
    end)
  end)
end)
