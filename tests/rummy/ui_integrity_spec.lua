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

    -- Verify waterfall buffer is read-only
    local buf = run_tab.get_waterfall_buf("test_run")
    assert.is_not_nil(buf)
    assert.is_false(vim.api.nvim_get_option_value("modifiable", { buf = buf }))

    run_tab.close("test_run")
    assert.is_false(run_tab.has_tab("test_run"))
  end)

  it("appends history entries to the waterfall", function()
    run_tab.open("test_run", "test_model")

    run_tab.append_history("test_run", {
      { scheme = "prompt", path = "prompt://1", status = 200, body = "Hello world", turn = 1 },
      { scheme = "summarize", path = "summarize://1", status = 200, body = "Greeted", turn = 1 },
    })

    local buf = run_tab.get_waterfall_buf("test_run")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local text = table.concat(lines, "\n")

    assert.is_not_nil(text:match("Hello world"), "Prompt body should be in waterfall")
    assert.is_not_nil(text:match("Greeted"), "Summary body should be in waterfall")
    assert.is_not_nil(text:match("<prompt"), "Should have XML prompt tag")
    assert.is_not_nil(text:match("<summarize"), "Should have XML summarize tag")

    run_tab.close("test_run")
  end)

  it("deduplicates history entries", function()
    run_tab.open("test_run", "test_model")

    local history = {
      { scheme = "prompt", path = "prompt://1", status = 200, body = "First", turn = 1 },
    }

    run_tab.append_history("test_run", history)
    run_tab.append_history("test_run", history)

    local buf = run_tab.get_waterfall_buf("test_run")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local count = 0
    for _, l in ipairs(lines) do
      if l:match("First") then count = count + 1 end
    end
    assert.are.equals(1, count, "Entry should appear only once")

    run_tab.close("test_run")
  end)

  it("incremental notifications build complete waterfall", function()
    run_tab.open("test_run", "test_model")

    -- First notification: just prompt
    run_tab.append_history("test_run", {
      { tool = "prompt", path = "prompt://1", status = 200, body = "What is 2+2?", turn = 1 },
    })

    -- Second notification: prompt + search (cumulative)
    run_tab.append_history("test_run", {
      { tool = "prompt", path = "prompt://1", status = 200, body = "What is 2+2?", turn = 1 },
      { tool = "search", path = "search://1", status = 200, body = "10 results", turn = 1 },
    })

    -- Third notification: all entries including turn 2 (cumulative)
    run_tab.append_history("test_run", {
      { tool = "prompt", path = "prompt://1", status = 200, body = "What is 2+2?", turn = 1 },
      { tool = "search", path = "search://1", status = 200, body = "10 results", turn = 1 },
      { tool = "set", path = "set://turn_2/known", status = 200, body = "", turn = 2, attributes = '{"target":"known://answer"}' },
      { tool = "summarize", path = "summarize://1", status = 200, body = "The answer is 4", turn = 2 },
    })

    local buf = run_tab.get_waterfall_buf("test_run")
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")

    assert.is_not_nil(text:match("What is 2%+2"), "Prompt missing")
    assert.is_not_nil(text:match("10 results"), "Search missing")
    assert.is_not_nil(text:match("<set"), "Set entry missing")
    assert.is_not_nil(text:match("The answer is 4"), "Summarize missing")
    assert.is_not_nil(text:match('turn n="1"'), "Turn 1 missing")
    assert.is_not_nil(text:match('turn n="2"'), "Turn 2 missing")

    run_tab.close("test_run")
  end)

  it("hidden schemes are not rendered", function()
    run_tab.open("test_hidden", "test_model")

    run_tab.append_history("test_hidden", {
      { tool = "prompt", path = "prompt://1", body = "Hello", turn = 1 },
      { tool = "user", path = "user://1", body = "user data", turn = 1 },
      { tool = "assistant", path = "assistant://1", body = "assistant data", turn = 1 },
      { tool = "instructions", path = "instructions://1", body = "system", turn = 1 },
      { tool = "known", path = "known://1", body = "known data", turn = 1 },
      { tool = "unknown", path = "unknown://1", body = "unknown data", turn = 1 },
      { tool = "update", path = "update://1", body = "visible update", turn = 1 },
    })

    local buf = run_tab.get_waterfall_buf("test_hidden")
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")

    assert.is_not_nil(text:match("<prompt"), "prompt should render")
    assert.is_not_nil(text:match("<update"), "update should render")
    assert.is_nil(text:match("<user"), "user should be hidden")
    assert.is_nil(text:match("<assistant"), "assistant should be hidden")
    assert.is_nil(text:match("<instructions"), "instructions should be hidden")
    assert.is_nil(text:match("<known"), "known should be hidden")
    assert.is_nil(text:match("<unknown"), "unknown should be hidden")

    run_tab.close("test_hidden")
  end)

  it("close_document appends closing tags", function()
    run_tab.open("test_close", "test_model")

    run_tab.append_history("test_close", {
      { tool = "prompt", path = "prompt://1", body = "Hello", turn = 1 },
    })
    run_tab.close_document("test_close")

    local buf = run_tab.get_waterfall_buf("test_close")
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")

    assert.is_not_nil(text:match("</turn>"), "Should have closing turn tag")
    assert.is_not_nil(text:match("</run>"), "Should have closing run tag")

    run_tab.close("test_close")
  end)

  it("blacklisted attributes are stripped", function()
    run_tab.open("test_blacklist", "test_model")

    run_tab.append_history("test_blacklist", {
      { tool = "set", path = "set://1", body = "", turn = 1,
        attributes = { file = "test.lua", merge = "big merge content", patch = "big patch content", target = "test.lua" } },
    })

    local buf = run_tab.get_waterfall_buf("test_blacklist")
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")

    assert.is_not_nil(text:match('file="test.lua"'), "file attribute should render")
    assert.is_nil(text:match("merge="), "merge should be blacklisted")
    assert.is_nil(text:match("patch="), "patch should be blacklisted")

    run_tab.close("test_blacklist")
  end)

  it("switching to existing tab does not create a new one", function()
    run_tab.open("test_run", "test_model")
    local tabs_after_first = #vim.api.nvim_list_tabpages()

    vim.cmd("tabnew")
    run_tab.open("test_run", "test_model")

    assert.are.equals(tabs_after_first + 1, #vim.api.nvim_list_tabpages(), "Should have the extra temp tab, not another run tab")

    run_tab.close("test_run")
  end)
end)
