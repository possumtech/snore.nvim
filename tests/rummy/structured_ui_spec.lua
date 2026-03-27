local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim structured turn rendering", function()
  before_each(function()
    rummy.setup()
  end)

  it("renders a full turn with markdown headers", function()
    vim.cmd("RummyToggle")
    local bufnr = vim.fn.bufnr("Rummy History")
    
    local turn_params = {
      id = "turn-456",
      headers = '{"model": "gpt-4o"}',
      request = "Optimizing the code...",
      reasoning_content = "The current implementation uses a loop...",
      content = "Refactored implementation: ...",
      usage = '{"tokens": 150}',
      is_complete = true
    }

    -- Trigger the markdown rendering
    ui.render_turn(turn_params)

    -- Verify that all headers are present in the buffer
    vim.wait(500, function()
      local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
      local buffer_text = table.concat(lines, "\n")
      return buffer_text:match("── Turn turn%-456") and
             buffer_text:match("─── PROMPT") and
             buffer_text:match("─── PACKETS")
    end)

    local final_text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
    assert.is_not_nil(final_text:match("── Turn turn%-456"))
    assert.is_not_nil(final_text:match("─── PROMPT"))
    assert.is_not_nil(final_text:match("─── PACKETS"))
    assert.is_not_nil(final_text:match("──── HEADERS"))
    assert.is_not_nil(final_text:match("──── REASONING"))
    assert.is_not_nil(final_text:match("──── CONTENT"))
    assert.is_not_nil(final_text:match("──── USAGE"))
    
    -- Verify content is present
    assert.is_not_nil(final_text:match("Optimizing the code"), "Request content should be present")
    assert.is_not_nil(final_text:match("The current implementation uses a loop"), "Reasoning content should be present")
  end)

  it("renders the new role-based JSON turn protocol correctly", function()
    local bufnr = vim.fn.bufnr("Rummy History")
    local turn_data = {
      sequence = 5,
      system = "Role system prompt",
      user = "Role user prompt",
      assistant = {
        content = "Raw assistant content",
        remark = "Granular remark",
        summary = "Concise summary"
      }
    }

    ui.render_json_turn("role-run", turn_data)

    local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
    assert.is_not_nil(text:match("── Turn 5"), "Turn header missing")
    assert.is_not_nil(text:match("─── PROMPT"), "Prompt section missing")
    assert.is_not_nil(text:match("Role user prompt"), "Prompt content missing")
    assert.is_not_nil(text:match("─── SUMMARY"), "Summary section missing")
    assert.is_not_nil(text:match("Concise summary"), "Summary content missing")
    assert.is_not_nil(text:match("─── PACKETS"), "Packets section missing")
    assert.is_not_nil(text:match("──── SYSTEM"), "System packet missing")
    assert.is_not_nil(text:match("Role system prompt"), "System content missing")
    assert.is_not_nil(text:match("──── CONTENT"), "Content packet missing")
    assert.is_not_nil(text:match("──── REMARK"), "Remark packet missing")
    assert.is_not_nil(text:match("Granular remark"), "Remark content missing")
  end)
end)
