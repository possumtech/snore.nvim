local M = {}

local function wrap_with_selection(prompt, opts)
  local mode = vim.fn.mode()
  local selection = nil
  
  if mode:match("[vV\22]") then
    selection = require("rummy.selection").get_selection()
  elseif opts.range > 0 then
    local start_pos = {0, opts.line1, 1, 0}
    local end_pos = {0, opts.line2, 1000, 0}
    selection = require("rummy.selection").get_selection(start_pos, end_pos, "V")
  end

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
      prompt = wrap_with_selection(opts.args, opts),
      projectBufferFiles = require("rummy.client").get_project_buffer_files()
    })
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("RummyAct", function(opts)
    require("rummy.client").send("act", {
      prompt = wrap_with_selection(opts.args, opts),
      projectBufferFiles = require("rummy.client").get_project_buffer_files()
    })
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("RummyRun", function(opts)
    local mode = vim.fn.mode()
    local selection = nil
    
    if mode:match("[vV\22]") then
      selection = require("rummy.selection").get_selection()
    elseif opts.range > 0 then
      local start_pos = {0, opts.line1, 1, 0}
      local end_pos = {0, opts.line2, 1000, 0}
      selection = require("rummy.selection").get_selection(start_pos, end_pos, "V")
    end
    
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
        require("rummy.client").send("act", { 
          prompt = packet,
          projectBufferFiles = require("rummy.client").get_project_buffer_files()
        })
      end
    end)
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("RummyTest", function(opts)
    local mode = vim.fn.mode()
    local selection = nil
    
    if mode:match("[vV\22]") then
      selection = require("rummy.selection").get_selection()
    elseif opts.range > 0 then
      local start_pos = {0, opts.line1, 1, 0}
      local end_pos = {0, opts.line2, 1000, 0}
      selection = require("rummy.selection").get_selection(start_pos, end_pos, "V")
    end
    
    local cmd = opts.args
    local params = ""

    if selection then
      local selected_text = selection:match("<selection.->\n(.-)\n</selection>")
      if cmd ~= "" then
        params = selected_text
      else
        cmd = selected_text
      end
    end

    if cmd == "" then
      vim.notify("Rummy: No test to run", vim.log.levels.ERROR)
      return
    end

    local full_cmd = cmd .. (params ~= "" and (" " .. params) or "")
    local output = vim.fn.system(full_cmd)
    local model = require("rummy.client").get_model_display()

    vim.ui.input({ prompt = "Send to " .. model .. "? [Message/ESC to cancel]: " }, function(input)
      if input then
        local packet = string.format('<selection command="%s">\n%s\n</selection>%s', cmd, output, input)
        require("rummy.client").send("test", { prompt = packet })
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

  vim.api.nvim_create_user_command("RummyStatus", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = require("rummy.client").get_relative_path(file)
    require("rummy.client").send("fileStatus", { path = rel })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyToggle", function()
    require("rummy.ui").toggle()
  end, {})

  -- Diff Management
  vim.api.nvim_create_user_command("RummyAccept", function()
    require("rummy.diff").accept()
  end, {})

  vim.api.nvim_create_user_command("RummyReject", function()
    require("rummy.diff").reject()
  end, {})

  vim.api.nvim_create_user_command("RummyNext", function()
    require("rummy.diff").next()
  end, {})

  vim.api.nvim_create_user_command("RummyPrev", function()
    require("rummy.diff").prev()
  end, {})

  vim.api.nvim_create_user_command("RummyPersona", function()
    local persona_dir = vim.fn.expand("~/.rummy/personas")
    if vim.fn.isdirectory(persona_dir) == 0 then
      vim.notify("Rummy: Persona directory not found at " .. persona_dir, vim.log.levels.ERROR)
      return
    end

    local files = vim.fn.globpath(persona_dir, "*.md", false, true)
    if #files == 0 then
      vim.notify("Rummy: No persona files (.md) found in " .. persona_dir, vim.log.levels.WARN)
      return
    end

    local display_names = {}
    local name_to_path = {}
    for _, f in ipairs(files) do
      local name = vim.fn.fnamemodify(f, ":t:r")
      table.insert(display_names, name)
      name_to_path[name] = f
    end

    vim.ui.select(display_names, { prompt = "Select Rummy Persona:" }, function(choice)
      if not choice then return end
      local path = name_to_path[choice]
      local lines = vim.fn.readfile(path)
      local content = table.concat(lines, "\n")
      
      require("rummy.client").send("persona", { text = content })
      vim.notify("Rummy: Persona set to '" .. choice .. "'")
    end)
  end, {})

  -- Session Management
  vim.api.nvim_create_user_command("RummyClear", function()
    require("rummy.client").send("clear", {})
  end, {})

  vim.api.nvim_create_user_command("RummyStop", function()
    require("rummy.client").send("stop", {})
  end, {})

  -- Roadmap & Meta
  vim.api.nvim_create_user_command("RummyNextTask", function()
    require("rummy.client").send("next_task", {})
  end, {})

  -- Context management via updateFiles
  vim.api.nvim_create_user_command("RummyActive", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = require("rummy.client").get_relative_path(file)
    require("rummy.client").send("updateFiles", {
      files = { { path = rel, visibility = "active" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyReadOnly", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = require("rummy.client").get_relative_path(file)
    require("rummy.client").send("updateFiles", {
      files = { { path = rel, visibility = "read_only" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyIgnore", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = require("rummy.client").get_relative_path(file)
    require("rummy.client").send("updateFiles", {
      files = { { path = rel, visibility = "ignored" } }
    })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyDrop", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = require("rummy.client").get_relative_path(file)
    require("rummy.client").send("updateFiles", {
      files = { { path = rel, visibility = "mappable" } }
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
    
    local range_prefix = ""
    if opts.range > 0 then
      range_prefix = opts.line1 .. "," .. opts.line2
    end

    if first_char == "?" then
      vim.cmd(range_prefix .. "RummyAsk " .. rest)
    elseif first_char == ":" then
      vim.cmd(range_prefix .. "RummyAct " .. rest)
    elseif first_char == "!" then
      vim.cmd(range_prefix .. "RummyRun " .. rest)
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
          drop = "RummyDrop",
          test = "RummyTest",
          status = "RummyStatus",
          persona = "RummyPersona",
        }
        local cmd_name = mapping[sub] or ("Rummy" .. sub:sub(1, 1):upper() .. sub:sub(2))
        local ok, err = pcall(vim.cmd, range_prefix .. cmd_name .. " " .. sub_args)
        if not ok then
          vim.notify("Rummy: Unknown or failed command /" .. sub .. ": " .. tostring(err), vim.log.levels.ERROR)
        end
      end
    else
      -- If no special char, default to Ask
      vim.cmd(range_prefix .. "RummyAsk " .. args)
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
