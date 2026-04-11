local rummy = require("rummy")
local ui = require("rummy.ui")
local client = require("rummy.client")
local h = require("tests.rummy.helpers")

describe("server payload handling", function()
  before_each(function()
    rummy.setup({ port = 3045 })
  end)

  it("renders detail with summary", function()
    ui.render_run_detail(h.make_detail({
      last_summary = "The answer is 42.",
    }))
    assert.is_not_nil(h.get_buffer_text():match("The answer is 42"))
  end)

  it("renders detail with history entries", function()
    ui.render_run_detail(h.make_detail({
      context = {
        history = {
          { scheme = "user", path = "user://1", status = "info", body = "Hello", turn = 1 },
          { scheme = "search", path = "search://1", status = "info", body = "10 results", turn = 1 },
        },
      },
    }))
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("user"), "User entry missing")
    assert.is_not_nil(text:match("Hello"), "User value missing")
    assert.is_not_nil(text:match("search"), "Search entry missing")
    assert.is_not_nil(text:match("10 results"), "Search value missing")
  end)

  it("renders detail with embedded newlines in summary", function()
    assert.has_no.errors(function()
      ui.render_run_detail(h.make_detail({
        last_summary = "done\nwith newline\r\nand crlf",
      }))
    end)
    assert.is_not_nil(h.get_buffer_text():match("done"))
  end)

  it("statusline does not crash after render", function()
    ui.render_run_detail(h.make_detail({ run = "sl_test" }))
    assert.has_no.errors(function()
      require("rummy.statusline").text()
    end)
  end)

  it("statusline shows run name", function()
    client.set_current_run("ccp_1")
    require("rummy.statusline").mark_dirty()
    local sl = require("rummy.statusline").text()
    assert.is_not_nil(sl:match("ccp_1"))
  end)

  it("handles detail with nil context gracefully", function()
    assert.has_no.errors(function()
      ui.render_run_detail({
        run = "nil-ctx",
        turn = 1,
        status = "completed",
        last_user_prompt = nil,
        last_summary = nil,
        context = nil,
      })
    end)
  end)
end)
