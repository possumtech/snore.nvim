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
  }

  if opts.bang or opts.noContext then
    params.noContext = true
  end

  if opts.reset then
    params.reset = true
  elseif not opts.noContext and not opts.bang then
    params.run = client.get_current_run()
  end

  if opts.fork then params.fork = true end

  local model = client.consume_selected_model()
  if model then
    params.model = model
  end

  params.projectBufferFiles = client.get_project_buffer_files()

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

local function needs_model(opts)
  local client = require("rummy.client")
  local has_run = client.get_current_run()
  local has_model = client.consume_selected_model()
  if has_model then
    client.set_selected_model(has_model) -- put it back, build_request_params will consume it
    return false
  end
  return not has_run or opts.reset or opts.fork
end

local function format_model_tokens(n)
  if not n or n == 0 then return nil end
  if n >= 1000000 then return string.format("%.0fM", n / 1000000) end
  if n >= 1000 then return string.format("%.0fk", n / 1000) end
  return tostring(n)
end

M.format_model_option = function(_, m)
  local name = m.display or m.alias or m.actual
  local ctx = format_model_tokens(m.context_length)
  if ctx then
    return name .. " (" .. ctx .. ")"
  end
  return name
end

M.pick_model_then = function(callback)
  local client = require("rummy.client")
  local models = client.get_available_models()
  if #models == 0 then
    client.send("getModels", {})
    local ok = vim.wait(3000, function() return #client.get_available_models() > 0 end, 50)
    if not ok then
      client.notify("No models available. Try RummyInit first.", vim.log.levels.WARN)
      return
    end
    models = client.get_available_models()
  end
  local options = {}
  local alias_map = {}
  for i, m in ipairs(models) do
    local label = M.format_model_option(i, m)
    table.insert(options, label)
    alias_map[label] = m.display or m.alias or m.actual
  end
  vim.ui.select(options, { prompt = "Select Model:" }, function(choice)
    if not choice then return end
    local alias = alias_map[choice]
    client.set_selected_model(alias)
    callback(alias)
  end)
end

M.ask = function(opts)
  if needs_model(opts) then
    M.pick_model_then(function()
      local params = build_request_params(opts)
      require("rummy.client").send("ask", params)
    end)
  else
    local params = build_request_params(opts)
    require("rummy.client").send("ask", params)
  end
end

M.act = function(opts)
  if needs_model(opts) then
    M.pick_model_then(function()
      local params = build_request_params(opts)
      require("rummy.client").send("act", params)
    end)
  else
    local params = build_request_params(opts)
    require("rummy.client").send("act", params)
  end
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
    local selected_text = selection:match("<selection.->\n(.-)\n</selection>")
    if cmd ~= "" then
      params = selected_text
    else
      cmd = selected_text
    end
  end

  if cmd == "" then
    require("rummy.client").notify("No command to run", vim.log.levels.ERROR)
    return
  end

  local full_cmd = cmd .. (params ~= "" and (" " .. params) or "")
  local output = vim.fn.system(full_cmd)
  local packet = string.format('<selection command="%s" type="output">\n%s\n</selection>', cmd, output)
  opts.args = packet
  local request_params = build_request_params(opts)
  require("rummy.client").send("act", request_params)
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

  vim.api.nvim_create_user_command("RummyRuns", function()
    local client = require("rummy.client")
    client.send("getRuns", {})
  end, {})

  vim.api.nvim_create_user_command("RummyRename", function(opts)
    local client = require("rummy.client")
    local run = client.get_current_run()
    if not run then
      client.notify("No active run to rename", vim.log.levels.WARN)
      return
    end
    local new_name = opts.args
    if new_name == "" then
      client.notify("Usage: RummyRename <name>", vim.log.levels.ERROR)
      return
    end
    if not new_name:match("^[a-z0-9_]+$") or #new_name > 20 then
      client.notify("Name must be [a-z0-9_], max 20 chars", vim.log.levels.ERROR)
      return
    end
    client.send("run/rename", { run = run, name = new_name })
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
          run = client.get_current_run(),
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
      run = client.get_current_run(),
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
    require("rummy.client").send("getEntries", { pattern = "*" })
  end, {})

  vim.api.nvim_create_user_command("RummyStatus", function(opts)
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = require("rummy.client").get_relative_path(file)
    require("rummy.client").send("getEntries", { pattern = rel })
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyToggle", function()
    require("rummy.ui").toggle()
  end, {})

  -- Diff Management
  vim.api.nvim_create_user_command("RummyAccept", function()
    require("rummy.diff").accept()
  end, {})

  vim.api.nvim_create_user_command("RummyAcceptEdits", function()
    require("rummy.diff").accept_edits()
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
      local run = client.get_current_run()
      local text = read_md_file(name_to_path, choice)
      if run then
        client.send("run/config", { run = run, persona = text })
      end
      client.set_persona_name(choice)
      client.notify("Persona set to '" .. choice .. "'")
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
        if action == "+" then
          client.send("skill/add", { name = name })
          client.notify("Skill added '" .. name .. "'")
        else
          client.send("skill/remove", { name = name })
          client.notify("Skill removed '" .. name .. "'")
        end
        return
      end
    end

    -- Picker: query server for active skills, then show toggle UI
    local names, name_to_path = list_md_files(skill_dir)
    if not names then return end

    client.query_skills(function(active_list)
      local active_set = {}
      for _, s in ipairs(active_list or {}) do active_set[s] = true end

      vim.ui.select(names, {
        prompt = "Toggle Rummy Skill:",
        format_item = function(name)
          return (active_set[name] and "[+] " or "[ ] ") .. name
        end,
      }, function(choice)
        if not choice then return end
        if active_set[choice] then
          client.send("skill/remove", { name = choice })
          client.notify("Skill removed '" .. choice .. "'")
        else
          client.send("skill/add", { name = choice })
          client.notify("Skill added '" .. choice .. "'")
        end
      end)
    end)
  end, { nargs = "?" })

  -- Session Management (client-side only — no phantom RPCs)
  vim.api.nvim_create_user_command("RummyStop", function()
    local client = require("rummy.client")
    local run = client.get_current_run()
    if run then
      client.send("run/abort", { run = run })
    end
    require("rummy.diff").abort()
    require("rummy.resolve").abort()
    client.notify("Stopped", vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyClear", function()
    local client = require("rummy.client")
    local run = client.get_current_run()
    if run then
      client.send("run/abort", { run = run })
    end
    require("rummy.diff").abort()
    require("rummy.resolve").abort()
    client.set_current_run(nil)
    client.reset_run_stats()
    require("rummy.ui").setup()
    client.notify("Run cleared", vim.log.levels.INFO)
  end, {})

  -- Arrow controls: temperature via getRun + run/config
  vim.api.nvim_create_user_command("RummyTempUp", function()
    local client = require("rummy.client")
    local run = client.get_current_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    client.send("getRun", { run = run }, false, function(result)
      local cur = result.temperature or 0.7
      local new_temp = math.min(2.0, cur + 0.1)
      client.send("run/config", { run = run, temperature = new_temp })
      client.notify("Temperature: " .. string.format("%.1f", new_temp))
    end)
  end, {})

  vim.api.nvim_create_user_command("RummyTempDown", function()
    local client = require("rummy.client")
    local run = client.get_current_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    client.send("getRun", { run = run }, false, function(result)
      local cur = result.temperature or 0.7
      local new_temp = math.max(0.0, cur - 0.1)
      client.send("run/config", { run = run, temperature = new_temp })
      client.notify("Temperature: " .. string.format("%.1f", new_temp))
    end)
  end, {})

  vim.api.nvim_create_user_command("RummyContextUp", function()
    require("rummy.client").context_up()
  end, {})

  vim.api.nvim_create_user_command("RummyContextDown", function()
    require("rummy.client").context_down()
  end, {})

  -- Wizard (Magic Document)
  vim.api.nvim_create_user_command("RummyWizard", function()
    require("rummy.wizard").summon()
  end, {})

  vim.api.nvim_create_user_command("RummyDismiss", function()
    require("rummy.wizard").dismiss()
  end, {})

  -- Context management via Pattern-based Actions
  vim.api.nvim_create_user_command("RummyActive", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("read", { path = pattern, persist = true })
    hud.mark_buffer("active")
    client.notify(pattern .. " → active")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyReadOnly", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("read", { path = pattern, persist = true, readonly = true })
    hud.mark_buffer("read_only")
    client.notify(pattern .. " → read-only")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyIgnore", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("store", { path = pattern, persist = true, ignore = true })
    hud.mark_buffer("ignored")
    client.notify(pattern .. " → ignored")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyDrop", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = opts.args ~= "" and opts.args or client.get_relative_path(vim.api.nvim_buf_get_name(0))
    client.send("store", { path = pattern, persist = true, clear = true })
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

    -- BTW: :AI... message → run/inject
    if args:sub(1, 3) == "..." then
      local message = args:sub(4):gsub("^%s+", "")
      local client = require("rummy.client")
      local run = client.get_current_run()
      if not run then
        client.notify("No active run", vim.log.levels.WARN)
        return
      end
      if message == "" then
        client.notify("No message to inject", vim.log.levels.WARN)
        return
      end
      client.send("run/inject", { run = run, message = message })
      client.notify("Injected: " .. message)
      return
    end

    local first_char = args:sub(1, 1)
    local prefix_len = 0
    if first_char == "?" or first_char == ":" or first_char == "!" then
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
          runs = "RummyRuns",
          rename = "RummyRename",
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
