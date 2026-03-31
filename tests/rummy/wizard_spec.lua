local client = require("rummy.client")
local wizard = require("rummy.wizard")
local statusline = require("rummy.statusline")

local sent = {}
local originals = {}
local selected_model = nil

local function install_mocks()
  sent = {}
  selected_model = nil
  originals.send = client.send
  client.send = function(method, params)
    table.insert(sent, { method = method, params = params })
  end
  originals.get_current_run = client.get_current_run
  client.get_current_run = function() return "wizard_run" end
  originals.get_relative_path = client.get_relative_path
  client.get_relative_path = function(p) return vim.fn.fnamemodify(p, ":t") end
  originals.notify = client.notify
  client.notify = function() end
  originals.has_interacted = client.has_interacted
  client.has_interacted = function() return false end
  originals.get_available_models = client.get_available_models
  client.get_available_models = function()
    return { { display = "test-model", alias = "test", actual = "test-model-v1" } }
  end
  originals.set_selected_model = client.set_selected_model
  client.set_selected_model = function(m) selected_model = m end
  originals.consume_selected_model = client.consume_selected_model
  client.consume_selected_model = function()
    local m = selected_model
    selected_model = nil
    return m
  end
  -- Auto-pick first option in vim.ui.select
  originals.ui_select = vim.ui.select
  vim.ui.select = function(items, opts, on_choice)
    if items and #items > 0 then on_choice(items[1]) end
  end
end

local function restore_mocks()
  client.send = originals.send
  client.get_current_run = originals.get_current_run
  client.get_relative_path = originals.get_relative_path
  client.notify = originals.notify
  client.has_interacted = originals.has_interacted
  client.get_available_models = originals.get_available_models
  client.set_selected_model = originals.set_selected_model
  client.consume_selected_model = originals.consume_selected_model
  vim.ui.select = originals.ui_select
  originals = {}
end

local function write_tmp(lines)
  local path = vim.fn.tempname() .. ".md"
  vim.fn.writefile(lines, path)
  vim.cmd("edit " .. path)
  return vim.api.nvim_get_current_buf(), path
end

local function last_sent()
  return sent[#sent]
end

describe("rummy.wizard", function()
  before_each(function()
    install_mocks()
  end)

  after_each(function()
    pcall(wizard.dismiss)
    restore_mocks()
  end)

  describe("summon and dismiss", function()
    it("enchants the current buffer", function()
      local buf, path = write_tmp({ ":AI/chat hello" })
      wizard.summon()
      assert.is_true(wizard.is_enchanted(buf))
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("dismisses the wizard", function()
      local buf, path = write_tmp({ ":AI/chat hello" })
      wizard.summon()
      wizard.dismiss()
      assert.is_false(wizard.is_enchanted(buf))
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("detects chat mode from :AI/chat", function()
      local buf, path = write_tmp({ ":AI/chat hello" })
      wizard.summon()
      assert.is_true(wizard.is_enchanted(buf))
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("detects fim mode from :AI[] marker", function()
      local buf, path = write_tmp({ "function greet()", "  :AI[return a greeting]", "end" })
      wizard.summon()
      assert.is_true(wizard.is_enchanted(buf))
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("prompts for model selection at summon time", function()
      local buf, path = write_tmp({ ":AI/chat hello" })
      local picked = false
      vim.ui.select = function(items, opts, on_choice)
        picked = true
        assert.is_not_nil(opts.prompt:match("Select Model"))
        on_choice(items[1])
      end
      wizard.summon()
      assert.is_true(picked, "Expected model picker at summon time")
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)
  end)

  describe("chat mode", function()
    it("prepends >> to topic on first save and sends act", function()
      local buf, path = write_tmp({ ":AI/chat about mudkips" })
      wizard.summon()
      vim.cmd("silent write")
      vim.wait(100)

      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local found_user_line = false
      for _, l in ipairs(lines) do
        if l:match("^>> about mudkips") then found_user_line = true end
      end
      assert.is_true(found_user_line, "Expected >> about mudkips in buffer")

      assert.is_not_nil(last_sent())
      assert.are.equals("act", last_sent().method)

      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("fires when >> is the last substantive line", function()
      local buf, path = write_tmp({
        ":AI/chat",
        ">> what are mudkips?",
        "Mudkips are water-type Pokemon.",
        "",
        ">> ",
      })
      wizard.summon()
      sent = {}
      vim.cmd("silent write")
      vim.wait(100)

      assert.is_not_nil(last_sent())
      assert.are.equals("act", last_sent().method)

      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("does not fire when last >> has model content after it", function()
      local buf, path = write_tmp({
        ":AI/chat",
        ">> hello",
        "Hi there!",
      })
      wizard.summon()
      sent = {}
      vim.cmd("silent write")
      vim.wait(100)

      assert.are.equals(0, #sent)

      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)
  end)

  describe("fim mode", function()
    it("sends act when :AI[hint] marker found on save", function()
      local buf, path = write_tmp({ "function greet()", "  :AI[return hello world]", "end" })
      wizard.summon()
      vim.cmd("silent write")
      vim.wait(100)

      assert.is_not_nil(last_sent())
      assert.are.equals("act", last_sent().method)
      assert.is_not_nil(last_sent().params.prompt:match("hello world"))

      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("sends act for empty :AI[] marker", function()
      local buf, path = write_tmp({ "local x = :AI[]" })
      wizard.summon()
      vim.cmd("silent write")
      vim.wait(100)

      assert.is_not_nil(last_sent())
      assert.are.equals("act", last_sent().method)
      assert.is_not_nil(last_sent().params.prompt:match("Infer what belongs"))

      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("does not fire when no markers present", function()
      local buf, path = write_tmp({ "just a normal file", "nothing special" })
      wizard.summon()
      sent = {}
      vim.cmd("silent write")
      vim.wait(100)

      assert.are.equals(0, #sent)

      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)
  end)

  describe("auto-accept", function()
    it("should_auto_accept returns true for enchanted file", function()
      local buf, path = write_tmp({ ":AI/chat hello" })
      local rel = vim.fn.fnamemodify(path, ":t")
      wizard.summon()
      assert.is_true(wizard.should_auto_accept(rel))
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("should_auto_accept returns false for non-enchanted file", function()
      assert.is_false(wizard.should_auto_accept("random_file.lua"))
    end)
  end)

  describe("statusline", function()
    it("shows wizard emoji when buffer is enchanted", function()
      local buf, path = write_tmp({ ":AI/chat hello" })
      wizard.summon()
      local text = statusline.text()
      assert.is_not_nil(text:match("🧙"), "Expected wizard emoji in statusline")
      os.remove(path)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("does not show wizard emoji when buffer is not enchanted", function()
      local text = statusline.text()
      assert.is_nil(text:match("🧙"))
    end)
  end)
end)
