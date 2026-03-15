local snore = require("snore")

describe("snore.nvim", function()
  before_each(function()
    snore.setup()
  end)

  it("can be required", function()
    assert.is_not_nil(snore)
  end)

  it("can setup without errors", function()
    assert.has_no.errors(function()
      snore.setup()
    end)
  end)

  it("registers user commands", function()
    local cmds = vim.api.nvim_get_commands({})
    assert.is_not_nil(cmds.SnoreToggle)
    assert.is_not_nil(cmds.SnoreAsk)
    assert.is_not_nil(cmds.SnoreAct)
    assert.is_not_nil(cmds.SnoreRun)
    assert.is_not_nil(cmds.SnoreAccept)
    assert.is_not_nil(cmds.SnoreReject)
  end)

  it("registers polite keymaps on explicit call", function()
    snore.apply_default_keymaps()
    local map = vim.fn.mapcheck("<leader>aa", "n")
    assert.is_not_nil(map)
    assert.are_not.equals("", map)
  end)

  it("executes AI? shorthand and attempts to communicate with live service", function()
    -- This test requires port 3045 to be active.
    -- If it fails, it confirms a SNORE service failure as per mandates.
    assert.has_no.errors(function()
      vim.cmd("AI? What is the capital of France?")
    end)
  end)

  it("handles subcommands via AI/ shorthand", function()
    assert.has_no.errors(function()
      vim.cmd("AI/clear")
    end)
  end)
end)
