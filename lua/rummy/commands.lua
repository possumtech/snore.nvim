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

local function build_request_params(opts)
  local client = require("rummy.client")
  local params = {
    prompt = wrap_with_selection(opts.args, opts),
    projectBufferFiles = client.get_project_buffer_files(),
  }

  if opts.bang then
    params.noContext = true
    params.projectBufferFiles = {}
  end

  if opts.reset then
    params.reset = true
  elseif opts.noContext then
    params.noContext = true
    params.projectBufferFiles = {}
  else
    params.runId = client.get_current_run_id()
  end

  if opts.fork then params.fork = true end

  local model = client.consume_selected_model()
  if model then
    params.model = model
    params.reset = true
  end

  local temp = client.get_temperature()
  if temp then params.temperature = temp end

  return params
end

local function list_md_files(dir)
  if vim.fn.isdirectory(dir) == 0 then
    require("rummy.client").notify("Directory not found at " .. dir, vim.log.levels.ERROR)
    return nil, nil
  end
  local files = vim.fn.globpath(dir, "*.md", false, true)
  if #files == 0 then
    require("rummy.client").notify("No .md files found in " .. dir, vim.log.levels.WARN)
    return nil, nil
  end
  local names = {}
  local name_to_path = {}
  for _, f in ipairs(files) do
    local name = vim.fn.fnamemodify(f, ":t:r")
    table.insert(names, name)
    name_to_path[name] = f
  end
  return names, name_to_path
end

local function read_md_file(name_to_path, name)
  return table.concat(vim.fn.readfile(name_to_path[name]), "\n")
end

M.ask = function(opts)
  local params = build_request_params(opts)
  require("rummy.client").send("ask", params)
end

M.act = function(opts)
  local params = build_request_params(opts)
  require("rummy.client").send("act", params)
end

M.run = function(opts)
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
    require("rummy.client").notify("No command to run", vim.log.levels.ERROR)
    return
  end

  local full_cmd = cmd .. (params ~= "" and (" " .. params) or "")
  local output = vim.fn.system(full_cmd)
  local client = require("rummy.client")
  local model = client.get_model_display()

  vim.ui.input({ prompt = "Send to " .. model .. "? [Message/ESC to cancel]: " }, function(input)
    if input then
      local packet = string.format('<selection command="%s" type="output">\n%s\n</selection>%s', cmd, output, input)
      local params = { 
        prompt = packet,
        projectBufferFiles = client.get_project_buffer_files()
      }
      
      if opts.reset then
        params.reset = true
      elseif opts.noContext then
        params.noContext = true
        params.projectBufferFiles = {}
      elseif opts.fork then
        params.fork = true
        params.runId = client.get_current_run_id()
      else
        params.runId = client.get_current_run_id()
      end

      client.send("act", params)
    end
  end)
end

M.setup = function()
  -- Register core commands according to v0.2.0 Protocol
  vim.api.nvim_create_user_command("RummyInit", function()
    require("rummy.client").init_project()
  end, {})

  vim.api.nvim_create_user_command("RummyAsk", M.ask, { nargs = "*", range = true, bang = true })
  vim.api.nvim_create_user_command("RummyAskNew", function(opts) 
    opts.reset = true
    M.ask(opts)
  end, { nargs = "*", range = true })
  vim.api.nvim_create_user_command("RummyAskDumb", function(opts)
    opts.noContext = true
    M.ask(opts)
  end, { nargs = "*", range = true })

  vim.api.nvim_create_user_command("RummyAct", M.act, { nargs = "*", range = true, bang = true })
  vim.api.nvim_create_user_command("RummyActNew", function(opts)
    opts.reset = true
    M.act(opts)
  end, { nargs = "*", range = true })
  vim.api.nvim_create_user_command("RummyActDumb", function(opts)
    opts.noContext = true
    M.act(opts)
  end, { nargs = "*", range = true })

  vim.api.nvim_create_user_command("RummyFork", function(opts)
    opts.fork = true
    M.act(opts)
  end, { nargs = "*", range = true })
  vim.api.nvim_create_user_command("RummyAskFork", function(opts)
    opts.fork = true
    M.ask(opts)
  end, { nargs = "*", range = true })
  vim.api.nvim_create_user_command("RummyActFork", function(opts)
    opts.fork = true
    M.act(opts)
  end, { nargs = "*", range = true })

  vim.api.nvim_create_user_command("RummyName", function(opts)
    local client = require("rummy.client")
    local storage = require("rummy.storage")
    local rid = client.get_current_run_id()
    if not rid then
      require("rummy.client").notify("No active run to name", vim.log.levels.WARN)
      return
    end
    if opts.args == "" then
      local label = storage.get_label(rid)
      require("rummy.client").notify("Active run is '" .. tostring(label or rid) .. "'", vim.log.levels.INFO)
    else
      storage.set_label(rid, opts.args)
      require("rummy.ui").update_title()
      require("rummy.client").notify("Run " .. rid .. " labeled as '" .. opts.args .. "'", vim.log.levels.INFO)
    end
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("RummyRuns", function()
    local storage = require("rummy.storage")
    local client = require("rummy.client")
    local labels = storage.list_labels()
    if #labels == 0 then
      require("rummy.client").notify("No labeled runs found", vim.log.levels.INFO)
      return
    end
    vim.ui.select(labels, {
      prompt = "Select Rummy Run:",
      format_item = function(item)
        return item .. " (" .. storage.get_run_id(item) .. ")"
      end,
    }, function(choice)
      if choice then
        local rid = storage.get_run_id(choice)
        client.set_current_run_id(rid)
        require("rummy.ui").show_run(rid)
        require("rummy.client").notify("Switched to run '" .. choice .. "'", vim.log.levels.INFO)
      end
    end)
  end, {})

  vim.api.nvim_create_user_command("RummyRename", function(opts)
    local storage = require("rummy.storage")
    local old, new = opts.args:match("^(%S+)%s+(%S+)$")
    if not old or not new then
      require("rummy.client").notify("Usage: RummyRename <old> <new>", vim.log.levels.ERROR)
      return
    end
    local rid = storage.get_run_id(old)
    if rid then
      storage.set_label(rid, new)
      require("rummy.ui").update_title()
      require("rummy.client").notify("Renamed '" .. old .. "' to '" .. new .. "'", vim.log.levels.INFO)
    else
      require("rummy.client").notify("Label '" .. old .. "' not found", vim.log.levels.ERROR)
    end
  end, { nargs = "+" })

  vim.api.nvim_create_user_command("RummyDelete", function(opts)
    local storage = require("rummy.storage")
    if opts.args == "" then return end
    storage.delete_label(opts.args)
    require("rummy.client").notify("Deleted label '" .. opts.args .. "'", vim.log.levels.INFO)
  end, { nargs = 1 })

  vim.api.nvim_create_user_command("RummyRun", M.run, { nargs = "*", range = true })

  vim.api.nvim_create_user_command("RummyTest", function(opts)
    local client = require("rummy.client")

    if opts.args ~= "" then
      M._test_command = opts.args
      require("rummy.client").notify("Test command set to '" .. opts.args .. "'", vim.log.levels.INFO)
      return
    end

    if not M._test_command then
      require("rummy.client").notify("No test command set. Use :RummyTest <command>", vim.log.levels.WARN)
      return
    end

    local output = vim.fn.system(M._test_command)
    local model = client.get_model_display()

    vim.ui.input({ prompt = "Send to " .. model .. "? [Message/ESC to cancel]: " }, function(input)
      if input then
        local packet = string.format('<selection command="%s" type="output">\n%s\n</selection>%s', M._test_command, output, input)
        client.send("act", {
          prompt = packet,
          projectBufferFiles = client.get_project_buffer_files(),
          runId = client.get_current_run_id(),
        })
      end
    end)
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("RummyTestAuto", function()
    local client = require("rummy.client")

    if not M._test_command then
      require("rummy.client").notify("No test command set. Use :RummyTest <command>", vim.log.levels.WARN)
      return
    end

    local output = vim.fn.system(M._test_command)
    local packet = string.format('<selection command="%s" type="output">\n%s\n</selection>', M._test_command, output)
    client.send("act", {
      prompt = packet,
      projectBufferFiles = client.get_project_buffer_files(),
      runId = client.get_current_run_id(),
    })
    require("rummy.client").notify("Test results sent to " .. client.get_model_display(), vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyPing", function()
    require("rummy.client").send("ping", {})
  end, {})

  vim.api.nvim_create_user_command("RummyDiscover", function()
    require("rummy.client").send("discover", {})
    require("rummy.client").notify("Discover sent — check " .. require("rummy.config").get("log_path") .. " for results", vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyModel", function(opts)
    local client = require("rummy.client")

    local function select_model(model_val, display)
      client.set_selected_model(model_val)
      require("rummy.client").notify("Next request will start a new run with " .. display, vim.log.levels.INFO)
    end

    if opts.args ~= "" then
      select_model(opts.args, opts.args)
      return
    end

    local models = client.get_available_models()

    if #models == 0 then
      client.send("getModels", {})
      local ok = vim.wait(3000, function() return #client.get_available_models() > 0 end, 50)
      if not ok then
        require("rummy.client").notify("No models available. Try RummyInit first.", vim.log.levels.WARN)
        return
      end
      models = client.get_available_models()
    end

    local options = {}
    local label_to_val = {}
    for _, m in ipairs(models) do
      local label = m.display or m.alias or m.actual
      local val = m.alias or m.actual
      table.insert(options, label)
      label_to_val[label] = val
    end

    vim.ui.select(options, {
      prompt = "Select Rummy Model:",
    }, function(choice)
      if choice then
        select_model(label_to_val[choice], choice)
      end
    end)
  end, { nargs = "?" })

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

  vim.api.nvim_create_user_command("RummyYolo", function()
    local diff = require("rummy.diff")
    diff.set_yolo(not diff.is_yolo())
  end, {})

  vim.api.nvim_create_user_command("RummyPersona", function()
    local names, name_to_path = list_md_files(require("rummy.config").get("persona_dir"))
    if not names then return end
    vim.ui.select(names, { prompt = "Select Rummy Persona:" }, function(choice)
      if not choice then return end
      local client = require("rummy.client")
      client.send("persona", { text = read_md_file(name_to_path, choice) })
      client.set_persona_name(choice)
      require("rummy.client").notify("Persona set to '" .. choice .. "'", vim.log.levels.INFO)
    end)
  end, {})

  vim.api.nvim_create_user_command("RummySkill", function(opts)
    local cfg = require("rummy.config")
    local client = require("rummy.client")
    local skill_dir = cfg.get("skill_dir")

    -- Direct add/remove by name
    if opts.args ~= "" then
      local action, name = opts.args:match("^([+-])(.+)$")
      if action and name then
        local path = skill_dir .. "/" .. name .. ".md"
        if action == "+" then
          if vim.fn.filereadable(path) == 0 then
            require("rummy.client").notify("Skill file not found: " .. path, vim.log.levels.ERROR)
            return
          end
          local content = table.concat(vim.fn.readfile(path), "\n")
          client.send("skill/add", { name = name, text = content })
          client.set_skill_active(name, true)
          require("rummy.client").notify("Skill added '" .. name .. "'", vim.log.levels.INFO)
        else
          client.send("skill/remove", { name = name })
          client.set_skill_active(name, false)
          require("rummy.client").notify("Skill removed '" .. name .. "'", vim.log.levels.INFO)
        end
        return
      end
    end

    -- Picker: toggle skills on/off
    local names, name_to_path = list_md_files(skill_dir)
    if not names then return end

    vim.ui.select(names, {
      prompt = "Toggle Rummy Skill:",
      format_item = function(name)
        return (client.is_skill_active(name) and "[+] " or "[ ] ") .. name
      end,
    }, function(choice)
      if not choice then return end
      if client.is_skill_active(choice) then
        client.send("skill/remove", { name = choice })
        client.set_skill_active(choice, false)
        require("rummy.client").notify("Skill removed '" .. choice .. "'", vim.log.levels.INFO)
      else
        client.send("skill/add", { name = choice, text = read_md_file(name_to_path, choice) })
        client.set_skill_active(choice, true)
        require("rummy.client").notify("Skill added '" .. choice .. "'", vim.log.levels.INFO)
      end
    end)
  end, { nargs = "?" })

  -- Session Management (client-side only — no phantom RPCs)
  vim.api.nvim_create_user_command("RummyClear", function()
    local client = require("rummy.client")
    local storage = require("rummy.storage")
    local rid = client.get_current_run_id()
    if rid then
      local label = storage.get_label(rid)
      if label then storage.delete_label(label) end
    end
    client.set_current_run_id(nil)
    require("rummy.ui").setup()
    require("rummy.client").notify("Session cleared", vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyStop", function()
    require("rummy.diff").abort()
    require("rummy.client").stop()
    require("rummy.client").notify("Stopped", vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyTempUp", function()
    local client = require("rummy.client")
    local t = client.get_temperature() or 1.0
    t = math.min(2.0, math.floor((t + 0.1) * 10 + 0.5) / 10)
    client.set_temperature(t)
    require("rummy.client").notify("Temperature " .. string.format("%.1f", t), vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyTempDown", function()
    local client = require("rummy.client")
    local t = client.get_temperature() or 1.0
    t = math.max(0.0, math.floor((t - 0.1) * 10 + 0.5) / 10)
    client.set_temperature(t)
    require("rummy.client").notify("Temperature " .. string.format("%.1f", t), vim.log.levels.INFO)
  end, {})

  -- Context management via Pattern-based Actions
  vim.api.nvim_create_user_command("RummyActive", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("activate", { pattern = pattern })
    hud.mark_buffer("active")
    client.notify(pattern .. " → active")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyReadOnly", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("readOnly", { pattern = pattern })
    hud.mark_buffer("read_only")
    client.notify(pattern .. " → read-only")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyIgnore", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("ignore", { pattern = pattern })
    hud.mark_buffer("ignored")
    client.notify(pattern .. " → ignored")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyDrop", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("drop", { pattern = pattern })
    hud.mark_buffer("mappable")
    client.notify(pattern .. " → dropped")
  end, { nargs = "?", complete = "file" })

  -- Base AI command
  vim.api.nvim_create_user_command("AI", function(opts)
    local args = opts.args
    if args == "" then
      require("rummy.ui").toggle()
      return
    end

    local first_char = args:sub(1, 1)
    local prefix_len = 0
    if first_char == "?" or first_char == ":" or first_char == "!" then
      -- Count leading prefix chars
      while args:sub(prefix_len + 1, prefix_len + 1) == first_char do
        prefix_len = prefix_len + 1
      end
    end

    local rest = args:sub(prefix_len + 1):gsub("^%s+", "")
    
    local range_prefix = ""
    if opts.range > 0 then
      range_prefix = opts.line1 .. "," .. opts.line2
    end

    if first_char == "?" or first_char == ":" then
      local new_opts = vim.deepcopy(opts)
      new_opts.args = rest
      if prefix_len == 2 then
        new_opts.reset = true
      elseif prefix_len == 3 then
        new_opts.noContext = true
      elseif prefix_len >= 4 then
        new_opts.fork = true
      end
      
      if first_char == "?" then
        M.ask(new_opts)
      else
        M.act(new_opts)
      end
    elseif first_char == "!" then
      local new_opts = vim.deepcopy(opts)
      new_opts.args = rest
      if prefix_len == 2 then
        new_opts.reset = true
      elseif prefix_len == 3 then
        new_opts.noContext = true
      elseif prefix_len >= 4 then
        new_opts.fork = true
      end
      
      M.run(new_opts)
    elseif first_char == "/" then
      local sub, sub_args = args:match("^/([^%s]+)%s*(.*)$")
      if sub then
        local mapping = {
          init = "RummyInit",
          ping = "RummyPing",
          discover = "RummyDiscover",
          model = "RummyModel",
          files = "RummyFiles",
          active = "RummyActive",
          readOnly = "RummyReadOnly",
          ignore = "RummyIgnore",
          drop = "RummyDrop",
          test = "RummyTest",
          testAuto = "RummyTestAuto",
          status = "RummyStatus",
          persona = "RummyPersona",
          skill = "RummySkill",
          name = "RummyName",
          runs = "RummyRuns",
          rename = "RummyRename",
          delete = "RummyDelete",
          clear = "RummyClear",
          stop = "RummyStop",
          accept = "RummyAccept",
          reject = "RummyReject",
          next = "RummyNext",
          prev = "RummyPrev",
          abort = "RummyStop",
          yolo = "RummyYolo",
        }
        local cmd_name = mapping[sub] or ("Rummy" .. sub:sub(1, 1):upper() .. sub:sub(2))
        local ok, err = pcall(vim.cmd, range_prefix .. cmd_name .. " " .. sub_args)
        if not ok then
          require("rummy.client").notify("Unknown or failed command /" .. sub .. ": " .. tostring(err), vim.log.levels.ERROR)
        end
      end
    else
      -- If no special char, default to Ask
      vim.cmd(range_prefix .. "RummyAsk " .. args)
    end
  end, { nargs = "*", range = true })

  -- Setup abbreviations so :AI? works like a command
  vim.cmd([[
    function! RummyAIAbbrev(chars)
      let l:line = getcmdline()
      let l:type = getcmdtype()
      if l:type == ':' && l:line ==# 'AI' . a:chars
        return 'AI ' . a:chars
      endif
      return 'AI' . a:chars
    endfunction

    cabbrev <expr> AI?    RummyAIAbbrev('?')
    cabbrev <expr> AI??   RummyAIAbbrev('??')
    cabbrev <expr> AI???  RummyAIAbbrev('???')
    cabbrev <expr> AI???? RummyAIAbbrev('????')
    cabbrev <expr> AI:    RummyAIAbbrev(':')
    cabbrev <expr> AI::   RummyAIAbbrev('::')
    cabbrev <expr> AI:::  RummyAIAbbrev(':::')
    cabbrev <expr> AI:::: RummyAIAbbrev('::::')
    cabbrev <expr> AI!    RummyAIAbbrev('!')
    cabbrev <expr> AI!!   RummyAIAbbrev('!!')
    cabbrev <expr> AI!!!  RummyAIAbbrev('!!!')
    cabbrev <expr> AI!!!! RummyAIAbbrev('!!!!')
    cabbrev <expr> AI/    RummyAIAbbrev('/')
  ]])
end

return M
