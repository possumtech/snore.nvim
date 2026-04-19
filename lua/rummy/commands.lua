local M = {}

-- Affirmative: this buffer's run, or nil. Three legitimate sources:
-- (1) tab membership — you're looking at a run's waterfall;
-- (2) buffer-local association — you walked a source buffer through
--     a picker and attached an alias;
-- (3) input buffer — its name encodes the run it serves.
-- No global fallback. No "last touched" heuristic.
local function active_run()
  local tab = require("rummy.run_tab").current_alias()
  if tab then return tab end
  if vim.b.rummy_run then return vim.b.rummy_run end
  local name = vim.api.nvim_buf_get_name(0)
  return name:match("^rummy://input/(.+)$")
end

-- True iff the current buffer is a real, editable file — a legitimate
-- surface on which we can attach a new run association. Scratch,
-- terminal, help, rummy://* synthetic buffers all fail this check.
local function is_real_buffer()
  local buf = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return false end
  if name:match("^rummy://") then return false end
  if vim.bo[buf].buftype ~= "" then return false end
  return true
end

local function refuse_no_buffer()
  require("rummy.client").notify("No buffer — open a file first", vim.log.levels.WARN)
end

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

-- Build a 2.0.0 `set run://<alias>` request that starts, continues,
-- or forks a run. Returns a table suitable for client.send("set", …).
--
-- `mode` picks ask vs. act. `opts.reset` bypasses this buffer's run
-- association (RummyAskNew / :: / ?? etc.) and forces an anonymous
-- start — the server synthesizes a new alias and capture_alias_if_new
-- re-binds this buffer to it on response.
local function build_run_set(opts, mode)
  local client = require("rummy.client")
  local run = (not opts.reset) and active_run() or nil
  local prompt = wrap_with_selection(opts.args, opts)
  local model = client.consume_selected_model() or (run and client.get_run_model(run))

  local attributes = { model = model, mode = mode }
  if opts.bang or opts.noRepo then attributes.noRepo = true end
  if opts.fork then attributes.fork = true end

  -- Empty alias → anonymous start; server synthesizes.
  local path = "run://" .. (run or "")
  return {
    path = path,
    body = prompt or "",
    attributes = attributes,
  }
end

local function associate_buffer(bufnr, alias)
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.b[bufnr].rummy_run = alias
  end
end

-- Resolve this buffer's run (or attach one via picker) and invoke
-- callback(alias, model). If `alias` is nil the caller is expected to
-- emit an anonymous `set run://` — capture_alias_if_new then attaches
-- the new alias to origin_buf when the server's response arrives.
local function resolve_run_then(callback)
  local client = require("rummy.client")
  local run_tab = require("rummy.run_tab")

  local existing = active_run()
  if existing then
    callback(existing, client.get_run_model(existing))
    return
  end

  if not is_real_buffer() then
    refuse_no_buffer()
    return
  end

  local origin_buf = vim.api.nvim_get_current_buf()

  client.send("getRuns", {}, false, function(runs)
    local items = { "New Run" }
    local run_map = {}
    for _, r in ipairs(runs or {}) do
      local label = r.run .. " [" .. tostring(r.turn or 0) .. "] " .. (r.summary or ""):sub(1, 40)
      table.insert(items, label)
      run_map[label] = r.run
    end

    vim.ui.select(items, { prompt = "Attach this buffer to:" }, function(choice)
      if not choice then return end
      if choice == "New Run" then
        -- Defer run creation to the caller's single `set run://` send.
        -- capture_alias_if_new binds origin_buf when the alias returns.
        M.pick_model_then(function(model)
          callback(nil, model)
        end, true)
      else
        local alias = run_map[choice]
        associate_buffer(origin_buf, alias)
        client.send("getRun", { run = alias }, false, function(result)
          if result and result.model then
            client.set_run_model(alias, result.model)
          end
          run_tab.open(alias, result and result.model)
          run_tab.append_history(alias, (result and result.context or {}).history, result and result.last_summary)
          callback(alias, result and result.model or client.get_run_model(alias))
        end)
      end
    end)
  end)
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

M.pick_model_then = function(callback, force_new)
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
    local model_alias = alias_map[choice]
    client.set_selected_model(model_alias)

    local run = active_run()
    if run then client.set_run_model(run, model_alias) end
    if run and not force_new then
      -- Hot-swap model on existing run via run:// attributes set.
      client.send("set", {
        path = "run://" .. run,
        attributes = { model = model_alias },
      })
      callback(model_alias)
    else
      -- 2.0.0: don't pre-create the run. Just record the model pick.
      -- The caller's combined `set run://` (with body, mode, model,
      -- and other attributes) will be what actually starts the run.
      -- Pre-creating spawned a mode-less empty ask loop that polluted
      -- every new-run start with a spurious first turn.
      callback(model_alias)
    end
  end)
end

-- When the server synthesizes a new alias (anonymous `set run://`),
-- the response carries `{ ok, alias }`. Capture it and bind it to the
-- origin buffer — the buffer that issued the command is the one that
-- "owns" the run going forward. No global state involved.
local function capture_alias_if_new(params)
  if params.path ~= "run://" then return nil end
  local client = require("rummy.client")
  local model = params.attributes and params.attributes.model
  local origin_buf = vim.api.nvim_get_current_buf()
  return function(result)
    if not (result and result.alias) then return end
    if model then client.set_run_model(result.alias, model) end
    if origin_buf and vim.api.nvim_buf_is_valid(origin_buf) then
      vim.b[origin_buf].rummy_run = result.alias
    end
    vim.schedule(function()
      require("rummy.run_tab").open(result.alias, model)
      vim.cmd("redrawstatus")
    end)
  end
end

local function send_run_set(params)
  require("rummy.client").send("set", params, false, capture_alias_if_new(params))
end

M.ask = function(opts)
  if opts.reset then
    M.pick_model_then(function()
      send_run_set(build_run_set(opts, "ask"))
    end, true)
  else
    resolve_run_then(function()
      send_run_set(build_run_set(opts, "ask"))
    end)
  end
end

M.act = function(opts)
  if opts.reset then
    M.pick_model_then(function()
      send_run_set(build_run_set(opts, "act"))
    end, true)
  else
    resolve_run_then(function()
      send_run_set(build_run_set(opts, "act"))
    end)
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
  require("rummy.client").send("set", build_run_set(opts, "act"))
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
    opts.noRepo = true
    M.ask(opts)
  end, { nargs = "*", range = true })

  vim.api.nvim_create_user_command("RummyAct", M.act, { nargs = "*", range = true, bang = true })
  vim.api.nvim_create_user_command("RummyActNew", function(opts)
    opts.reset = true
    M.act(opts)
  end, { nargs = "*", range = true })
  vim.api.nvim_create_user_command("RummyActDumb", function(opts)
    opts.noRepo = true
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
    local run_tab = require("rummy.run_tab")

    if not is_real_buffer() and not active_run() then
      refuse_no_buffer()
      return
    end

    local origin_buf = vim.api.nvim_get_current_buf()

    client.send("getRuns", {}, false, function(runs)
      local items = { "New Run" }
      local run_map = {}
      for _, r in ipairs(runs or {}) do
        local label = r.run .. " [" .. tostring(r.turn or 0) .. "] " .. (r.summary or ""):sub(1, 40)
        table.insert(items, label)
        run_map[label] = r.run
      end

      vim.ui.select(items, { prompt = "Attach this buffer to:" }, function(choice)
        if not choice then return end
        if choice == "New Run" then
          -- `set run://` with an empty body just starts an empty run;
          -- that's legitimate from RummyRuns, where the user isn't
          -- issuing a prompt yet. capture_alias_if_new will bind the
          -- returned alias to origin_buf.
          M.pick_model_then(function(model)
            client.send("set", {
              path = "run://",
              body = "",
              attributes = { model = model },
            }, false, capture_alias_if_new({
              path = "run://",
              attributes = { model = model },
            }))
          end, true)
        else
          local alias = run_map[choice]
          associate_buffer(origin_buf, alias)
          client.send("getRun", { run = alias }, false, function(result)
            if result and result.model then
              client.set_run_model(alias, result.model)
            end
            run_tab.open(alias, result and result.model)
            run_tab.append_history(alias, (result and result.context or {}).history, result and result.last_summary)
          end)
        end
      end)
    end)
  end, {})

  vim.api.nvim_create_user_command("RummyRename", function(opts)
    local client = require("rummy.client")
    local run = active_run()
    if not run then
      client.notify("No active run to rename", vim.log.levels.WARN)
      return
    end
    local new_name = opts.args
    if new_name == "" then
      client.notify("Usage: RummyRename <name>", vim.log.levels.ERROR)
      return
    end
    if not new_name:match("^[a-zA-Z0-9_]+$") or #new_name > 20 then
      client.notify("Name must be [a-zA-Z0-9_], max 20 chars", vim.log.levels.ERROR)
      return
    end
    -- mv on the run:// entry is the 2.0.0 rename primitive.
    client.send("mv", {
      run = run,
      from = "run://" .. run,
      to = "run://" .. new_name,
    }, false, function()
      vim.schedule(function()
        require("rummy.state").rename_run(run, new_name)
        require("rummy.run_tab").rename(run, new_name)
        -- Retarget every buffer currently associated with the old alias.
        -- Buffer-per-run means the association is authoritative; drifting
        -- buffer-locals would leave orphans.
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.b[buf].rummy_run == run then
            vim.b[buf].rummy_run = new_name
          end
        end
        client.notify("Renamed to '" .. new_name .. "'", nil, new_name)
        vim.cmd("redrawstatus")
      end)
    end)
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
        local run = active_run()
        local model_alias = client.consume_selected_model() or client.get_run_model(run)
        client.send("set", {
          path = "run://" .. (run or ""),
          body = packet,
          attributes = { model = model_alias, mode = "act" },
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
    local run = active_run()
    local model_alias = client.consume_selected_model() or client.get_run_model(run)
    client.send("set", {
      path = "run://" .. (run or ""),
      body = packet,
      attributes = { model = model_alias, mode = "act" },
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
    local run = active_run()

    if opts.args ~= "" then
      client.set_selected_model(opts.args)
      if run then
        -- Hot-swap the model attribute on the existing run://.
        client.set_run_model(run, opts.args)
        client.send("set", {
          path = "run://" .. run,
          attributes = { model = opts.args },
        })
        client.notify("Model: " .. opts.args, nil, run)
      else
        -- No existing run: just record the pick. Next ask/act will use
        -- it. Not spawning a phantom empty run just to carry the choice.
        client.notify("Model: " .. opts.args .. " (queued for next run)")
      end
      return
    end

    -- Bare :RummyModel — show picker.
    if not run and not is_real_buffer() then
      refuse_no_buffer()
      return
    end
    M.pick_model_then(function() end)
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("RummyFiles", function()
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    -- 2.0.0 getEntries is run-scoped with a filter shape.
    client.send("getEntries", { run = run, pattern = "*", scheme = "file" })
  end, {})

  vim.api.nvim_create_user_command("RummyStatus", function(opts)
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
    local rel = client.get_relative_path(file)
    client.send("getEntries", { run = run, pattern = rel, scheme = "file" })
  end, { nargs = "?", complete = "file" })

  local return_tabpage = nil

  vim.api.nvim_create_user_command("RummyToggle", function()
    local run_tab = require("rummy.run_tab")
    local alias = run_tab.current_alias()
    if alias then
      -- On a run tab — go back to the tab we came from
      if return_tabpage and vim.api.nvim_tabpage_is_valid(return_tabpage) then
        vim.api.nvim_set_current_tabpage(return_tabpage)
      else
        vim.cmd("tabprevious")
      end
      return_tabpage = nil
    else
      -- Not on a run tab — remember where we are, then focus the run tab
      return_tabpage = vim.api.nvim_get_current_tabpage()
      local run = active_run()
      if run and run_tab.has_tab(run) then
        run_tab.focus(run)
      elseif run then
        run_tab.open(run)
      end
    end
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
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end

    client.send("listPersonas", {}, false, function(available)
      if type(available) ~= "table" or #available == 0 then
        client.notify("No personas found", vim.log.levels.INFO)
        return
      end

      local names = {}
      for _, p in ipairs(available) do table.insert(names, p.name) end

      vim.ui.select(names, { prompt = "Select Rummy Persona:" }, function(choice)
        if not choice then return end
        client.send("persona/set", { run = run, name = choice })
        client.set_persona_name(choice)
        client.notify("Persona set to '" .. choice .. "'")
      end)
    end)
  end, {})

  vim.api.nvim_create_user_command("RummySkill", function(opts)
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end

    -- Direct add/remove by name
    if opts.args ~= "" then
      local action, name = opts.args:match("^([+-])(.+)$")
      if action and name then
        if action == "+" then
          client.send("skill/add", { run = run, name = name })
          client.notify("Skill added '" .. name .. "'")
        else
          client.send("skill/remove", { run = run, name = name })
          client.notify("Skill removed '" .. name .. "'")
        end
        return
      end
    end

    -- Fetch available skills from server, then query active for toggle UI
    client.send("listSkills", {}, false, function(available)
      if type(available) ~= "table" or #available == 0 then
        client.notify("No skills found", vim.log.levels.INFO)
        return
      end

      client.query_skills(function(active_list)
        local active_set = {}
        for _, s in ipairs(active_list or {}) do active_set[s.name] = true end

        local names = {}
        for _, s in ipairs(available) do table.insert(names, s.name) end

        vim.ui.select(names, {
          prompt = "Toggle Rummy Skill:",
          format_item = function(name)
            return (active_set[name] and "[+] " or "[ ] ") .. name
          end,
        }, function(choice)
          if not choice then return end
          if active_set[choice] then
            client.send("skill/remove", { run = run, name = choice })
            client.notify("Skill removed '" .. choice .. "'")
          else
            client.send("skill/add", { run = run, name = choice })
            client.notify("Skill added '" .. choice .. "'")
          end
        end)
      end)
    end)
  end, { nargs = "?" })

  -- Session Management — cancel is a run:// state transition.
  local function cancel_run(run)
    require("rummy.client").send("set", {
      path = "run://" .. run,
      state = "cancelled",
    })
  end

  vim.api.nvim_create_user_command("RummyStop", function()
    local client = require("rummy.client")
    local run = active_run()
    if run then cancel_run(run) end
    require("rummy.diff").abort()
    require("rummy.resolve").abort()
    require("rummy.stream").abort_all()
    client.notify("Stopped", vim.log.levels.INFO)
  end, {})

  vim.api.nvim_create_user_command("RummyClear", function()
    local client = require("rummy.client")
    local run = active_run()
    if run then
      cancel_run(run)
      require("rummy.run_tab").close(run)
      -- Detach this buffer from the run it owned, if any.
      if vim.b.rummy_run == run then vim.b.rummy_run = nil end
    end
    require("rummy.diff").abort()
    require("rummy.resolve").abort()
    require("rummy.stream").abort_all()
    client.notify("Run cleared", vim.log.levels.INFO)
  end, {})

  -- Temperature: fetch current value, clamp, write back via run:// attrs.
  local function set_temperature(new_temp)
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    client.send("set", {
      path = "run://" .. run,
      attributes = { temperature = new_temp },
    })
    client.notify("Temperature: " .. string.format("%.1f", new_temp))
  end

  vim.api.nvim_create_user_command("RummyTempUp", function()
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    client.send("getRun", { run = run }, false, function(result)
      local cur = result.temperature or 0.7
      set_temperature(math.min(2.0, cur + 0.1))
    end)
  end, {})

  vim.api.nvim_create_user_command("RummyTempDown", function()
    local client = require("rummy.client")
    local run = active_run()
    if not run then client.notify("No active run", vim.log.levels.WARN); return end
    client.send("getRun", { run = run }, false, function(result)
      local cur = result.temperature or 0.7
      set_temperature(math.max(0.0, cur - 0.1))
    end)
  end, {})

  vim.api.nvim_create_user_command("RummyContextUp", function()
    require("rummy.client").context_up(active_run())
  end, {})

  vim.api.nvim_create_user_command("RummyContextDown", function()
    require("rummy.client").context_down(active_run())
  end, {})

  -- File constraints — project-scoped, glob-friendly, no run required.
  -- `file/constraint` is the typed RPC; see PLUGINS.md §11.5.
  local function constraint_pattern(opts)
    local client = require("rummy.client")
    return opts.args ~= "" and opts.args
      or client.get_relative_path(vim.api.nvim_buf_get_name(0))
  end

  vim.api.nvim_create_user_command("RummyActive", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = constraint_pattern(opts)
    client.send("file/constraint", { pattern = pattern, visibility = "active" })
    hud.mark_buffer("active")
    client.notify(pattern .. " → active")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyReadOnly", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = constraint_pattern(opts)
    client.send("file/constraint", { pattern = pattern, visibility = "readonly" })
    hud.mark_buffer("read_only")
    client.notify(pattern .. " → read-only")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyIgnore", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = constraint_pattern(opts)
    client.send("file/constraint", { pattern = pattern, visibility = "ignore" })
    hud.mark_buffer("ignored")
    client.notify(pattern .. " → ignored")
  end, { nargs = "?", complete = "file" })

  vim.api.nvim_create_user_command("RummyDrop", function(opts)
    local client = require("rummy.client")
    local hud = require("rummy.hud")
    local pattern = constraint_pattern(opts)
    client.send("file/drop", { pattern = pattern })
    hud.mark_buffer("mappable")
    client.notify(pattern .. " → dropped")
  end, { nargs = "?", complete = "file" })

  -- Base AI command
  vim.api.nvim_create_user_command("AI", function(opts)
    local args = opts.args
    if args == "" then
      vim.cmd("RummyToggle")
      return
    end

    -- BTW: :AI... message → inject via set run://<alias> body=<msg>.
    -- 2.0.0: body-only set on an existing run is a continuation inject.
    if args:sub(1, 3) == "..." then
      local message = args:sub(4):gsub("^%s+", "")
      local client = require("rummy.client")
      local run = active_run()
      if not run then
        client.notify("No active run", vim.log.levels.WARN)
        return
      end
      if message == "" then
        client.notify("No message to inject", vim.log.levels.WARN)
        return
      end
      client.send("set", {
        path = "run://" .. run,
        body = message,
      })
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
        new_opts.noRepo = true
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
        new_opts.noRepo = true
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
