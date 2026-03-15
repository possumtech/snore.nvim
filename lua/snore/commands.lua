local M = {}

M.setup = function()
  -- Register core commands
  vim.api.nvim_create_user_command("SnoreToggle", function()
    require("snore.ui").toggle()
  end, {})

  vim.api.nvim_create_user_command("SnoreAsk", function(opts)
    require("snore.ui").ask(opts.args)
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("SnoreAct", function(opts)
    require("snore.ui").act(opts.args)
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("SnoreRun", function(opts)
    require("snore.ui").run(opts.args)
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("SnoreClear", function()
    require("snore.client").send({ action = "clear" })
  end, {})

  vim.api.nvim_create_user_command("SnoreStop", function()
    require("snore.client").send({ action = "stop" })
  end, {})

  vim.api.nvim_create_user_command("SnoreModel", function(opts)
    require("snore.client").send({ action = "model", alias = opts.args })
  end, { nargs = 1 })

  vim.api.nvim_create_user_command("SnoreAgent", function(opts)
    require("snore.client").send({ action = "agent", alias = opts.args })
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("SnoreAccept", function()
    require("snore.diff").accept()
  end, {})

  vim.api.nvim_create_user_command("SnoreReject", function()
    require("snore.diff").reject()
  end, {})

  vim.api.nvim_create_user_command("SnoreNext", function()
    require("snore.diff").next()
  end, {})

  vim.api.nvim_create_user_command("SnorePrev", function()
    require("snore.diff").prev()
  end, {})

  vim.api.nvim_create_user_command("SnoreActive", function(opts)
    require("snore.context").add_active(opts.args)
  end, { nargs = 1, complete = "file" })

  vim.api.nvim_create_user_command("SnoreReadOnly", function(opts)
    require("snore.context").add_readonly(opts.args)
  end, { nargs = 1, complete = "file" })

  vim.api.nvim_create_user_command("SnoreIgnore", function(opts)
    require("snore.context").add_ignore(opts.args)
  end, { nargs = 1, complete = "file" })

  vim.api.nvim_create_user_command("SnoreTree", function()
    require("snore.context").tree()
  end, {})

  vim.api.nvim_create_user_command("SnoreFullTree", function()
    require("snore.context").full_tree()
  end, {})

  vim.api.nvim_create_user_command("SnoreNextTask", function()
    require("snore.client").send({ action = "next_task" })
  end, {})

  vim.api.nvim_create_user_command("SnoreSave", function(opts)
    require("snore.client").send({ action = "save", name = opts.args })
  end, { nargs = 1 })

  vim.api.nvim_create_user_command("SnoreLoad", function(opts)
    require("snore.client").send({ action = "load", name = opts.args })
  end, { nargs = 1 })

  vim.api.nvim_create_user_command("SnoreTest", function()
    require("snore.client").send({ action = "test" })
  end, {})

  vim.api.nvim_create_user_command("SnoreRalph", function()
    require("snore.client").send({ action = "ralph" })
  end, {})

  vim.api.nvim_create_user_command("AI", function(opts)
    local args = opts.args
    if args == "" then
      require("snore.ui").toggle()
      return
    end

    local first_char = args:sub(1, 1)
    local rest = args:sub(2):gsub("^%s+", "")

    if first_char == "?" then
      require("snore.ui").ask(rest)
    elseif first_char == ":" then
      require("snore.ui").act(rest)
    elseif first_char == "!" then
      require("snore.ui").run(rest)
    elseif first_char == "/" then
      local sub, sub_args = args:match("^/([^%s]+)%s*(.*)$")
      if sub then
        local cmd_name = "Snore" .. sub:sub(1, 1):upper() .. sub:sub(2)
        -- Special cases for naming differences if any
        if sub == "readOnly" then cmd_name = "SnoreReadOnly" end
        if sub == "next_task" then cmd_name = "SnoreNextTask" end
        if sub == "Tree" then cmd_name = "SnoreFullTree" end
        
        local full_cmd = cmd_name
        if sub_args and sub_args ~= "" then
          full_cmd = full_cmd .. " " .. sub_args
        end
        
        local ok_cmd, err_cmd = pcall(vim.cmd, full_cmd)
        if not ok_cmd then
          vim.notify("SNORE: Command failed: " .. tostring(err_cmd), vim.log.levels.ERROR)
        end
      end
    else
      -- Default is Ask
      require("snore.ui").ask(args)
    end
  end, { nargs = "*" })

  -- setup abbreviations for AI shorthands
  -- We only abbreviate "AI" and then the user can type the rest.
  -- This avoids E474 for invalid abbreviation names like "AI?".
  vim.cmd([[
    cabbrev <expr> AI (getcmdtype() == ':' && getcmdline() ==# 'AI') ? 'AI' : 'AI'
  ]])
end

return M
