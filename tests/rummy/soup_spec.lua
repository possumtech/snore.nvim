local ui = require("rummy.ui")

describe("rummy.nvim soup of errors", function()
  it("survives vim.NIL everywhere in render_json_turn", function()
    local turn_data = {
      sequence = vim.NIL,
      role = vim.NIL,
      context = vim.NIL
    }
    
    local ok, err = pcall(function()
      ui.render_json_turn("run-id", turn_data)
    end)
    
    if not ok then
      print("\n--- CRASH CAUGHT (role=NIL) ---")
      print(err)
    end
    assert.is_true(ok, "Failed on role=NIL")

    local turn_data2 = {
      sequence = 0,
      role = {
        system = vim.NIL,
        user = vim.NIL,
        assistant = vim.NIL
      },
      context = {
        files = vim.NIL
      }
    }
    
    local ok2, err2 = pcall(function()
      ui.render_json_turn("run-id", turn_data2)
    end)
    
    if not ok2 then
      print("\n--- CRASH CAUGHT (assistant=NIL) ---")
      print(err2)
    end
    assert.is_true(ok2, "Failed on assistant=NIL")
    
    local turn_data3 = {
      sequence = 0,
      role = {
        system = "SYS",
        user = "USR",
        assistant = {
          content = vim.NIL
        }
      },
      context = {
        files = {
          { path = vim.NIL, content = vim.NIL }
        }
      }
    }
    
    local ok3, err3 = pcall(function()
      ui.render_json_turn("run-id", turn_data3)
    end)
    
    if not ok3 then
      print("\n--- CRASH CAUGHT (content=NIL) ---")
      print(err3)
    end
    assert.is_true(ok3, "Failed on content=NIL")
  end)
end)
