local M = {}

local function wrap_with_selection(prompt)
  local selection = require("rummy.selection").get_selection()
  if selection then
    return selection .. (prompt or "")
  end
  return prompt
end

M.setup = function()
  -- Register core commands according to v0.2.0 Protocol
  vim.api.nvim_create_user_command("RummyInit", function()
    require("rummy.client").init_project()
  end, {})

  vim.api.nvim_create_user_command("RummyAsk", function(opts)
    require("rummy.client").send("ask", {
      prompt = wrap_with_selection(opts.args),
      activeFiles = require("rummy.client").get_active_files()
    })
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("RummyAct", function(opts)
    require("rummy.client").send("act", {
      prompt = wrap_with_selection(opts.args),
      activeFiles = require("rummy.client").get_active_files()
    })
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("RummyRun", function(opts)
    local selection = require("rummy.selection").get_selection()
    local cmd = opts.args
    local params = ""

    -- Visual Selection Protocol for Run mode
    if selection then
      -- Extract raw text from the selection XML for local execution
      local selected_text = selection:match("<selection.->\n(.-)\n</selection>")
      if cmd ~= "" then
        -- Command = annotation, Parameters = selection
        params = selected_text
      else
        -- Command = selection
        cmd = selected_text
      end
    end

    if cmd == "" then
      vim.notify("Rummy: No command to run", vim.log.levels.ERROR)
      return
    end

    local full_cmd = cmd .. (params ~= "" and (" " .. params) or "")
    local output = vim.fn.system(full_cmd)
    local model = require("rummy.client").get_model_display()

    vim.ui.input({ prompt = "Send to " .. model .. "? [Message/ESC to cancel]: " }, function(input)
      if input then
        local packet = string.format('<selection command="%s">\n%s\n</selection>%s', cmd, output, input)
        require("rummy.client").send("run", { prompt = packet })
      end
    end)
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("RummyPing", function()
    require("rummy.client").send("ping", {})
  end, {})

  vim.api.nvim_create_user_command("RummyModels", function()
    require("rummy.client").send("getModels", {})
  end, {})

  vim.api.nvim_create_user_command("RummyFiles", function()
    require("rummy.client").send("getFiles", {})
  end, {})

  vim.api.nvim_create_user_command("RummyToggle", function()
    require("rummy.ui").toggle()
  end, {})

  -- Context management via updateFiles
  vim.api.nvim_create_user_command("RummyActive", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    require("rummy.client").send("updateFiles", {
      files = { { path = file, visibility = "active" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyReadOnly", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    require("rummy.client").send("updateFiles", {
      files = { { path = file, visibility = "read_only" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyIgnore", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    require("rummy.client").send("updateFiles", {
      files = { { path = file, visibility = "ignored" } }
    })
  end, { nargs = "?", complete = "file" })

  -- Base AI command
  vim.api.nvim_create_user_command("AI", function(opts)
    local args = opts.args
    if args == "" then
      require("rummy.ui").toggle()
      return
    end

    local first_char = args:sub(1, 1)
    local rest = args:sub(2):gsub("^%s+", "")

    if first_char == "?" then
      vim.cmd(opts.line1 .. "," .. opts.line2 .. "RummyAsk " .. rest)
    elseif first_char == ":" then
      vim.cmd(opts.line1 .. "," .. opts.line2 .. "RummyAct " .. rest)
    elseif first_char == "!" then
      vim.cmd(opts.line1 .. "," .. opts.line2 .. "RummyRun " .. rest)
    elseif first_char == "/" then
      local sub, sub_args = args:match("^/([^%s]+)%s*(.*)$")
      if sub then
        local mapping = {
          init = "RummyInit",
          ping = "RummyPing",
          models = "RummyModels",
          files = "RummyFiles",
          active = "RummyActive",
          readOnly = "RummyReadOnly",
          ignore = "RummyIgnore",
        }
        local cmd_name = mapping[sub] or ("Rummy" .. sub:sub(1, 1):upper() .. sub:sub(2))
        local ok, err = pcall(vim.cmd, cmd_name .. " " .. sub_args)
        if not ok then
          vim.notify("Rummy: Unknown or failed command /" .. sub .. ": " .. tostring(err), vim.log.levels.ERROR)
        end
      end
    else
      -- If no special char, default to Ask
      vim.cmd(opts.line1 .. "," .. opts.line2 .. "RummyAsk " .. args)
    end
  end, { nargs = "*", range = true })

  -- Setup abbreviations so :AI? works like a command
  vim.cmd([[
    cabbrev <expr> AI? (getcmdtype() == ':' && getcmdline() ==# 'AI?') ? 'AI ?' : 'AI?'
    cabbrev <expr> AI: (getcmdtype() == ':' && getcmdline() ==# 'AI:') ? 'AI :' : 'AI:'
    cabbrev <expr> AI! (getcmdtype() == ':' && getcmdline() ==# 'AI!') ? 'AI !' : 'AI!'
    cabbrev <expr> AI/ (getcmdtype() == ':' && getcmdline() ==# 'AI/') ? 'AI /' : 'AI/'
  ]])
end

return M
