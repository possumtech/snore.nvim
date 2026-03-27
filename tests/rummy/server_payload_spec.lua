local rummy = require("rummy")
local ui = require("rummy.ui")
local client = require("rummy.client")

describe("server payload handling", function()
  before_each(function()
    rummy.setup({ port = 3045 })
  end)

  -- Real payloads from the server, with vim.NIL where JSON had null
  local function make_turn(overrides)
    local turn = {
      sequence = 0,
      system = "You are an assistant.",
      user = "required_tools: todo known unknown\nallowed_tools: todo known unknown read drop env summary\n\nHello",
      context = "<context/>\n",
      errors = {},
      warnings = {},
      infos = {},
      files = {},
      assistant = {
        content = vim.NIL,
        reasoning_content = vim.NIL,
        todo = {},
        next_todo = vim.NIL,
        known = vim.NIL,
        unknown = vim.NIL,
        summary = vim.NIL,
      },
      usage = { prompt_tokens = 100, completion_tokens = 50, total_tokens = 150 },
      model = { alias = "xpro", actual = "x-ai/grok-4", display = "xpro" },
    }
    if overrides then
      for k, v in pairs(overrides) do
        if k == "assistant" then
          for ak, av in pairs(v) do turn.assistant[ak] = av end
        else
          turn[k] = v
        end
      end
    end
    return turn
  end

  it("renders a turn where all optional fields are null", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-null", make_turn())
    end)
  end)

  it("renders a turn with summary", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-summary", make_turn({
        assistant = { summary = "The answer is 42." },
      }))
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_not_nil(text:match("The answer is 42"))
  end)

  it("renders a turn with next_todo containing vim.NIL fields", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-todo", make_turn({
        assistant = {
          next_todo = { tool = "read", argument = "AGENTS.md", description = vim.NIL, completed = false },
        },
      }))
    end)
  end)

  it("renders a turn with known and unknown as strings", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-known", make_turn({
        assistant = {
          known = "The file exists.",
          unknown = "",
        },
      }))
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_not_nil(text:match("The file exists"))
  end)

  it("renders warnings as promoted section", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-warn", make_turn({
        warnings = {{ content = "No summary provided.", protocol = "warning" }},
      }))
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_not_nil(text:match("WARNINGS"))
    assert.is_not_nil(text:match("No summary provided"))
  end)

  it("strips tool metadata preamble from user prompt", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-preamble", make_turn())
    end)
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr("Rummy History"), 0, -1, false), "\n")
    assert.is_nil(text:match("required_tools"))
    assert.is_nil(text:match("allowed_tools"))
    assert.is_not_nil(text:match("Hello"))
  end)

  it("statusline does not crash with all-null turn data", function()
    ui.render_json_turn("run-statusline", make_turn())
    assert.has_no.errors(function()
      require("rummy.statusline").text()
    end)
  end)

  it("statusline shows run alias after render", function()
    -- render_json_turn doesn't go through client dispatch, so we
    -- simulate the state the client would set
    client.set_current_run_id("run-sl-1")
    require("rummy.storage").set_label("run-sl-1", "xpro")
    ui.render_json_turn("run-sl-1", make_turn())
    local sl = require("rummy.statusline").text()
    assert.is_not_nil(sl:match("xpro"))
    require("rummy.storage").delete_label("xpro")
  end)

  it("handles \\r\\n line endings in content", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-crlf", make_turn({
        assistant = { content = "line1\r\nline2\r\nline3" },
      }))
    end)
  end)

  it("handles embedded newlines in all fields", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-newlines", make_turn({
        assistant = {
          content = "first\nsecond\r\nthird",
          known = "fact one\nfact two\r\nfact three",
          unknown = "question\none\r\ntwo",
          summary = "done\nwith newline",
        },
        warnings = {{ content = "line\nbreak", protocol = "warning" }},
      }))
    end)
  end)

  it("handles newlines in system prompt", function()
    assert.has_no.errors(function()
      ui.render_json_turn("run-sys-nl", make_turn({
        system = "You are an assistant.\r\n\r\nFollow these rules:\r\n1. Be helpful\r\n2. Be concise",
      }))
    end)
  end)
end)
