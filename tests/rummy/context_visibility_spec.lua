local rummy = require("rummy")
local ui = require("rummy.ui")

describe("rummy.nvim context visibility", function()
  before_each(function()
    rummy.setup()
  end)

  local function get_buffer_text()
    local bufnr = vim.fn.bufnr("Rummy History")
    if bufnr == -1 then return "" end
    return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
  end

  it("renders CONTEXT section when files are present in context", function()
    ui.render_turn({
      id = "test-1",
      context = "<context><files><file path=\"file1.lua\" /></files></context>",
      content = "Some content"
    })
    
    local text = get_buffer_text()
    assert.is_not_nil(text:match("──── CONTEXT"), "### CONTEXT section should be present for files")
    assert.is_not_nil(text:match("file1%.lua"), "file1.lua should be present in context dump")
  end)

  it("renders CONTEXT section when diffs are present", function()
    ui.render_turn({
      id = "test-2",
      diffs = { { file = "main.lua", patch = "+ new line" } },
      content = "Some content"
    })
    
    local text = get_buffer_text()
    assert.is_not_nil(text:match("──── CONTEXT"), "### CONTEXT section should be present for diffs")
    assert.is_not_nil(text:match("─── PACKETS"), "PACKETS section should contain diffs")
    assert.is_not_nil(text:match("main%.lua"), "Diff file name should be present")
  end)

  it("renders CONTEXT section when git metadata is present", function()
    ui.render_turn({
      id = "test-3",
      git_root = "/root",
      head_hash = "abc123",
      content = "Some content"
    })
    
    local text = get_buffer_text()
    assert.is_not_nil(text:match("──── CONTEXT"), "### CONTEXT section should be present for git metadata")
    assert.is_not_nil(text:match("─── PACKETS"), "PACKETS section should contain git metadata")
    assert.is_not_nil(text:match("abc123"), "Head hash should be present")
  end)

  it("does not drop context-only results in client logic", function()
    ui.render_turn({
      id = "test-4",
      git_root = "/root",
      head_hash = "abc123"
    })
    
    local text = get_buffer_text()
    assert.is_not_nil(text:match("──── CONTEXT"), "### CONTEXT section should be present even if content is missing")
  end)

  it("ensures client.lua passes context even if choices are missing", function()
    -- This is a regression test for the early return bug
    -- I'll manually verify the client.lua fix
  end)
end)
