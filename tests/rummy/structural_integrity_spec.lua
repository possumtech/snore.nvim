local rummy = require("rummy")
local ui = require("rummy.ui")
local h = require("tests.rummy.helpers")

describe("rummy.nvim structural integrity", function()
  before_each(function()
    rummy.setup({ port = 3045 })
  end)

  it("renders run header with alias, turn, and status", function()
    ui.render_run_detail(h.make_detail({
      run = "my_run",
      turn = 3,
      status = "completed",
    }))
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("── my_run → Turn 3: completed ──"))
  end)

  it("renders last_user_prompt and last_summary inline", function()
    ui.render_run_detail(h.make_detail({
      last_user_prompt = "What is the meaning of life?",
      last_summary = "42, according to Douglas Adams.",
    }))
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("What is the meaning of life"), "Prompt missing")
    assert.is_not_nil(text:match("42, according to Douglas Adams"), "Summary missing")
  end)

  it("renders context section with telemetry", function()
    ui.render_run_detail(h.make_detail({
      context = {
        telemetry = {
          prompt_tokens = 5000,
          completion_tokens = 200,
          total_tokens = 5200,
          cost = 0.0156,
        },
      },
    }))
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("─── context"), "Context section missing")
    assert.is_not_nil(text:match("──── telemetry"), "Telemetry subsection missing")
    assert.is_not_nil(text:match("prompt_tokens: 5000"), "Prompt tokens missing")
    assert.is_not_nil(text:match("completion_tokens: 200"), "Completion tokens missing")
    assert.is_not_nil(text:match("total_tokens: 5200"), "Total tokens missing")
    assert.is_not_nil(text:match("%$0%.015600"), "Cost missing")
  end)

  it("renders history entries with scheme and preview", function()
    ui.render_run_detail(h.make_detail({
      context = {
        history = {
          { scheme = "user", path = "user://1", status = "info", value = "Hello world", turn = 1 },
          { scheme = "summary", path = "summary://1", status = "summary", value = "Greeted the user.", turn = 1 },
        },
      },
    }))
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("──── history"), "History section missing")
    assert.is_not_nil(text:match("user"), "User entry missing")
    assert.is_not_nil(text:match("Hello world"), "User value missing")
    assert.is_not_nil(text:match("summary"), "Summary entry missing")
    assert.is_not_nil(text:match("Greeted the user"), "Summary value missing")
  end)

  it("renders reasoning and content sections", function()
    ui.render_run_detail(h.make_detail({
      context = {
        reasoning = {
          { path = "reasoning://1", value = "I need to think about this.", turn = 1 },
        },
        content = {
          { path = "content://1", value = "Here is my response.", turn = 1 },
        },
      },
    }))
    local text = h.get_buffer_text()
    assert.is_not_nil(text:match("──── reasoning"), "Reasoning section missing")
    assert.is_not_nil(text:match("I need to think about this"), "Reasoning content missing")
    assert.is_not_nil(text:match("──── content"), "Content section missing")
    assert.is_not_nil(text:match("Here is my response"), "Content value missing")
  end)

  it("omits empty sections", function()
    ui.render_run_detail(h.make_detail({
      last_user_prompt = "",
      last_summary = "",
      context = {
        telemetry = {},
        reasoning = {},
        content = {},
        history = {},
      },
    }))
    local text = h.get_buffer_text()
    assert.is_nil(text:match("──── telemetry"), "Empty telemetry should not render")
    assert.is_nil(text:match("──── reasoning"), "Empty reasoning should not render")
    assert.is_nil(text:match("──── content"), "Empty content should not render")
    assert.is_nil(text:match("──── history"), "Empty history should not render")
  end)
end)
