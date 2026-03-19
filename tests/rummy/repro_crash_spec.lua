local ui = require("rummy.ui")

describe("rummy.nvim crash prevention", function()
  it("no longer crashes with userdata when content is null (vim.NIL)", function()
    local null_val = vim.NIL
    
    local turn = {
      id = "test-run-0",
      display_id = 0,
      run_id = "test-run",
      context = {
        files = { { path = "test.lua", content = null_val } }
      },
      content = "Some content",
      is_complete = true
    }

    local status, err = pcall(function()
      ui.render_turn(turn)
    end)

    assert.is_true(status, "The UI should NOT crash with vim.NIL content: " .. tostring(err))
  end)

  it("no longer crashes when top-level fields are null", function()
    local turn = {
      id = "test-run-1",
      display_id = 1,
      run_id = "test-run",
      content = vim.NIL, 
      is_complete = true
    }

    local status, err = pcall(function()
      ui.render_turn(turn)
    end)

    assert.is_true(status, "The UI should NOT crash with vim.NIL top-level content: " .. tostring(err))
  end)
end)
