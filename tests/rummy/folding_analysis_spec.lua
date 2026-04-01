local rummy = require("rummy")
local ui = require("rummy.ui")
local h = require("tests.rummy.helpers")

describe("rummy.nvim folding", function()
  before_each(function()
    rummy.setup()
  end)

  it("assigns correct fold levels to each section type", function()
    vim.cmd("RummyToggle")

    ui.render_run_detail(h.make_detail({
      run = "fold_test",
      turn = 2,
      status = "completed",
      last_summary = "All done.",
      context = {
        telemetry = { prompt_tokens = 200, completion_tokens = 100, total_tokens = 300, cost = 0.001 },
        history = {
          { scheme = "user", path = "user://1", status = "info", value = "Hello", turn = 1 },
          { scheme = "summary", path = "summary://1", status = "summary", value = "Greeted.", turn = 1 },
        },
      },
    }))

    local lines = h.get_buffer_lines()
    local found = { l1 = false, l2 = false, l3 = false, l4 = false }

    for _, line in ipairs(lines) do
      if line:match("^── fold_test") then found.l1 = true end
      if line:match("^─── context") then found.l2 = true end
      if line:match("^──── telemetry") then found.l3 = true end
      if line:match("^───── user") then found.l4 = true end
    end

    assert.is_true(found.l1, "Level 1 fold header missing")
    assert.is_true(found.l2, "Level 2 fold header missing")
    assert.is_true(found.l3, "Level 3 fold header missing")
    assert.is_true(found.l4, "Level 4 fold header missing")
  end)

  it("re-render replaces content cleanly", function()
    vim.cmd("RummyToggle")

    ui.render_run_detail(h.make_detail({ run = "first", last_summary = "Version 1" }))
    ui.render_run_detail(h.make_detail({ run = "second", last_summary = "Version 2" }))

    local text = h.get_buffer_text()
    assert.is_nil(text:match("first"), "Old run should not be present")
    assert.is_not_nil(text:match("second"), "New run should be present")
    assert.is_nil(text:match("Version 1"), "Old summary should not be present")
    assert.is_not_nil(text:match("Version 2"), "New summary should be present")
  end)
end)
