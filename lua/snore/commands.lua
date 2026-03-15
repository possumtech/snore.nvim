local M = {}

M.setup = function()
  -- Register core commands according to v0.2.0 Protocol
  vim.api.nvim_create_user_command("SnoreInit", function()
    require("snore.client").init_project()
  end, {})

  vim.api.nvim_create_user_command("SnoreAsk", function(opts)
    require("snore.client").send("ask", {
      prompt = opts.args,
      activeFiles = {}
    })
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("SnoreAct", function(opts)
    require("snore.client").send("act", {
      prompt = opts.args,
      activeFiles = {}
    })
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("SnorePing", function()
    require("snore.client").send("ping", {})
  end, {})

  vim.api.nvim_create_user_command("SnoreModels", function()
    require("snore.client").send("getModels", {})
  end, {})

  vim.api.nvim_create_user_command("SnoreFiles", function()
    require("snore.client").send("getFiles", {})
  end, {})

  vim.api.nvim_create_user_command("SnoreToggle", function()
    require("snore.ui").toggle()
  end, {})

  -- Context management via updateFiles
  vim.api.nvim_create_user_command("SnoreActive", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    require("snore.client").send("updateFiles", {
      files = { { path = file, visibility = "active" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("SnoreReadOnly", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    require("snore.client").send("updateFiles", {
      files = { { path = file, visibility = "read_only" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("SnoreIgnore", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    require("snore.client").send("updateFiles", {
      files = { { path = file, visibility = "ignored" } }
    })
  end, { nargs = "?", complete = "file" })

  -- Base AI command
  vim.api.nvim_create_user_command("AI", function(opts)
    local args = opts.args
    if args == "" then
      require("snore.ui").toggle()
      return
    end

    local first_char = args:sub(1, 1)
    local rest = args:sub(2):gsub("^%s+", "")

    if first_char == "?" then
      vim.cmd("SnoreAsk " .. rest)
    elseif first_char == ":" then
      vim.cmd("SnoreAct " .. rest)
    elseif first_char == "!" then
      require("snore.ui").run(rest)
    elseif first_char == "/" then
      local sub, sub_args = args:match("^/([^%s]+)%s*(.*)$")
      if sub then
        local mapping = {
          init = "SnoreInit",
          ping = "SnorePing",
          models = "SnoreModels",
          files = "SnoreFiles",
          active = "SnoreActive",
          readOnly = "SnoreReadOnly",
          ignore = "SnoreIgnore",
        }
        local cmd_name = mapping[sub] or ("Snore" .. sub:sub(1, 1):upper() .. sub:sub(2))
        local ok, err = pcall(vim.cmd, cmd_name .. " " .. sub_args)
        if not ok then
          vim.notify("SNORE: Unknown or failed command /" .. sub .. ": " .. tostring(err), vim.log.levels.ERROR)
        end
      end
    else
      -- If no special char, default to Ask
      vim.cmd("SnoreAsk " .. args)
    end
  end, { nargs = "*" })

  -- Setup abbreviations so :AI? works like a command
  vim.cmd([[
    cabbrev <expr> AI? (getcmdtype() == ':' && getcmdline() ==# 'AI?') ? 'AI ?' : 'AI?'
    cabbrev <expr> AI: (getcmdtype() == ':' && getcmdline() ==# 'AI:') ? 'AI :' : 'AI:'
    cabbrev <expr> AI! (getcmdtype() == ':' && getcmdline() ==# 'AI!') ? 'AI !' : 'AI!'
    cabbrev <expr> AI/ (getcmdtype() == ':' && getcmdline() ==# 'AI/') ? 'AI /' : 'AI/'
  ]])
end

return M
