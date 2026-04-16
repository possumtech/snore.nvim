local rummy = require("rummy")
local run_tab = require("rummy.run_tab")

describe("rummy.nvim UI integrity", function()
  before_each(function()
    rummy.setup()
  end)

  it("opens a run tab with a waterfall buffer", function()
    local tabs_before = #vim.api.nvim_list_tabpages()

    run_tab.open("test_run", "test_model")

    local tabs_after = #vim.api.nvim_list_tabpages()
    assert.are.equals(tabs_before + 1, tabs_after, "A new tab should have been opened")

    assert.is_true(run_tab.has_tab("test_run"))
    assert.are.equals("test_run", run_tab.current_alias())

    -- Verify buffer is read-only
    local buf = vim.api.nvim_get_current_buf()
    assert.is_false(vim.api.nvim_get_option_value("modifiable", { buf = buf }))

    -- Clean up
    run_tab.close("test_run")
    assert.is_false(run_tab.has_tab("test_run"))
  end)

  it("appends history entries to the waterfall", function()
    run_tab.open("test_run", "test_model")

    run_tab.append_history("test_run", {
      { scheme = "prompt", path = "prompt://1", status = 200, body = "Hello world", turn = 1 },
      { scheme = "summarize", path = "summarize://1", status = 200, body = "Greeted", turn = 1 },
    })

    local buf = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local text = table.concat(lines, "\n")

    assert.is_not_nil(text:match("Hello world"), "Prompt body should be in waterfall")
    assert.is_not_nil(text:match("Greeted"), "Summary body should be in waterfall")
    assert.is_not_nil(text:match("<prompt"), "Should have XML prompt tag")
    assert.is_not_nil(text:match("<summarize"), "Should have XML summarize tag")

    -- Clean up
    run_tab.close("test_run")
  end)

  it("deduplicates history entries", function()
    run_tab.open("test_run", "test_model")

    local history = {
      { scheme = "prompt", path = "prompt://1", status = 200, body = "First", turn = 1 },
    }

    run_tab.append_history("test_run", history)
    run_tab.append_history("test_run", history)

    local buf = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local count = 0
    for _, l in ipairs(lines) do
      if l:match("First") then count = count + 1 end
    end
    assert.are.equals(1, count, "Entry should appear only once")

    run_tab.close("test_run")
  end)

  it("switching to existing tab does not create a new one", function()
    run_tab.open("test_run", "test_model")
    local tabs_after_first = #vim.api.nvim_list_tabpages()

    -- Switch away
    vim.cmd("tabnew")
    -- Switch back
    run_tab.open("test_run", "test_model")

    assert.are.equals(tabs_after_first + 1, #vim.api.nvim_list_tabpages(), "Should have the extra temp tab, not another run tab")

    run_tab.close("test_run")
  end)
end)
