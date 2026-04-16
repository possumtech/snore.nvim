-- Response and notification routing.
-- Updates state, triggers UI/HUD side effects.
-- Aligned with CLIENT.md v2 interface.

local M = {}
local state = require("rummy.state")

local function log(msg)
  require("rummy.transport").log(msg)
end

local function redraw_statusline()
  require("rummy.statusline").mark_dirty()
  vim.cmd("redrawstatus")
end

local function safe_echo(text, hl)
  if #text > 70 then text = text:sub(1, 69) .. "…" end
  pcall(vim.api.nvim_echo, {{ text, hl or "None" }}, false, {})
end

-- ── Response handler ────────────────────────────────────────────────

M.handle_response = function(req_meta, result)
  local method = tostring(req_meta.method):upper()

  if method == "INIT" then
    log("INIT: project initialized (projectId=" .. tostring(result.projectId) .. ")")
  elseif method == "GETMODELS" then
    state.set_available_models(result)
  elseif method == "DISCOVER" then
    log("DISCOVER: " .. vim.json.encode(result))
  elseif method == "GETRUNS" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      if #result == 0 then
        require("rummy.client").notify("No runs found", vim.log.levels.INFO)
        return
      end
      local items = {}
      local alias_map = {}
      for _, r in ipairs(result) do
        local alias = r.run or r
        local turn = r.turn or "?"
        local status = r.status or 0
        local summary = r.summary or ""
        local label = alias .. " → Turn " .. tostring(turn) .. ": " .. tostring(status)
        if summary ~= "" then
          label = label .. " — " .. summary:sub(1, 60)
        end
        table.insert(items, label)
        alias_map[label] = alias
      end
      vim.ui.select(items, { prompt = "Select Run:" }, function(choice)
        if not choice then return end
        local alias = alias_map[choice]
        state.set_current_run(alias)
        redraw_statusline()
        require("rummy.client").send("getRun", { run = alias })
      end)
    end)
  elseif method == "GETRUN" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      if result.run then state.set_current_run(result.run) end
      if result.model then state.set_run_model(result.model) end
      if result.status then state.set_run_status(result.status) end
      if result.turn then state.set_run_turn(result.turn) end
      redraw_statusline()
      local run_tab = require("rummy.run_tab")
      run_tab.open(result.run, result.model)
      run_tab.append_history(result.run, (result.context or {}).history, result.last_summary)
    end)
  elseif method == "RUN/RENAME" then
    vim.schedule(function()
      if result.run then
        local old = state.get_current_run()
        state.set_current_run(result.run)
        require("rummy.run_tab").rename(old, result.run)
        require("rummy.client").notify("Renamed to '" .. result.run .. "'")
        redraw_statusline()
      end
    end)
  elseif method == "RUN/CONFIG" then
    vim.schedule(function()
      require("rummy.client").notify("Config updated")
      redraw_statusline()
    end)
  elseif method == "GETENTRIES" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      local state_map = { full = "active", summary = "active", index = "active", stored = "ignored" }
      local hud = require("rummy.hud")
      for _, entry in ipairs(result) do
        local vis = state_map[entry.state]
        if vis then
          local path = entry.path
          for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_loaded(buf) then
              local name = state.get_relative_path(vim.api.nvim_buf_get_name(buf))
              if name == path then
                hud.mark_buffer(vis, buf)
              end
            end
          end
        end
      end
      redraw_statusline()
    end)
  elseif method == "GET" or method == "STORE" then
    -- fire-and-forget confirmations
  elseif result.status then
    log("STATUS: " .. tostring(result.status))
    if type(result.status) == "number" then
      state.set_run_status(result.status)
      if result.run then state.set_current_run(result.run) end
      if result.turn then state.set_run_turn(result.turn) end
      vim.schedule(function()
        redraw_statusline()
        require("rummy.ui").on_run_state(state.get_current_run(), result)
      end)
      if result.status >= 400 then
        local turn_id = result.turn or result.sequence
        local msg = string.format("%s: %d (Turn %s)", state.get_model_display(), result.status, tostring(turn_id))
        vim.schedule(function() vim.notify(msg, vim.log.levels.ERROR) end)
      end
    end
  end
end

-- ── Notification handlers ───────────────────────────────────────────

M.handle_run_state = function(params)
  if params.run then
    if params.run ~= state.get_current_run() then state.reset_run_stats() end
    state.set_current_run(params.run)
  end

  if params.turn ~= nil then state.set_run_turn(params.turn) end
  if params.status ~= nil then state.set_run_status(params.status) end

  if params.summary and params.summary ~= "" then
    state.set_run_status_text(params.summary)
  end

  local tel = params.telemetry or {}
  if tel.prompt_tokens ~= nil then
    state.set_run_tokens(tel.prompt_tokens, tel.completion_tokens or 0)
  end
  if tel.context_tokens ~= nil then
    state.set_turn_tokens(tel.context_tokens)
  end
  if tel.cost ~= nil then state.set_run_cost(tel.cost) end
  if tel.modelAlias and tel.modelAlias ~= "" then
    state.set_model_display(tel.modelAlias)
    state.set_run_model(tel.modelAlias)
  end
  if tel.context_size ~= nil then
    state.set_context_max(tel.context_size)
    if not state.get_context_effective() then state.set_context_effective(tel.context_size) end
  end

  require("rummy.run_tab").append_history(params.run, params.history, params.summary)
  local hud = require("rummy.hud")
  hud.clear_all_virtual_text()
  redraw_statusline()

  if state.get_run_status_text() then
    hud.show("✓ " .. state.get_run_status_text())
    safe_echo(state.get_model_display() .. ": " .. state.get_run_status_text())
  end

  -- Toast update entries (body replaces value in v2)
  local history = params.history or {}
  for _, item in ipairs(history) do
    if type(item) == "table" then
      local tool = item.tool or (item.path and item.path:match("^(.-)://")) or ""
      local text = item.body or ""
      if tool == "update" and text ~= "" then
        hud.show("◉ " .. text)
      end
    end
  end

end

M.handle_run_progress = function(params)
  if params.run then
    if params.run ~= state.get_current_run() then state.reset_run_stats() end
    state.set_current_run(params.run)
  end
  local model_info = (type(params.model) == "table") and params.model or {}
  local display = model_info.alias or model_info.actual
  if display and display ~= "" then
    state.set_model_display(tostring(display))
  end
  local status = params.status or "thinking"
  local seq = params.turn ~= nil and params.turn or params.sequence
  state.set_run_status(status)
  if seq ~= nil then state.set_run_turn(seq) end

  if status == "thinking" and seq == 0 then
    state.set_run_status_text(nil)
  end

  local msg = state.get_model_display()
  if seq then msg = msg .. " [" .. tostring(seq) .. "]" end
  if status == "retrying" then
    msg = msg .. ": Retrying (protocol violation)…"
  elseif state.get_run_status_text() then
    msg = msg .. ": " .. state.get_run_status_text()
  else
    msg = msg .. ": …"
  end
  vim.schedule(function()
    safe_echo(msg, status == "retrying" and "WarningMsg" or nil)
    redraw_statusline()

    local hud = require("rummy.hud")
    local status_icon = ({ thinking = "◌", processing = "◉", retrying = "↻" })[status] or ""
    local vtext = status_icon .. " " .. state.get_model_display()
    if seq then vtext = vtext .. " [" .. tostring(seq) .. "]" end
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and state.is_project_file(vim.api.nvim_buf_get_name(buf)) then
        hud.set_virtual_text(buf, vtext)
      end
    end

    require("rummy.run_tab").update_status(params.run, status, seq)
  end)
end

M.handle_error = function(payload)
  log("ERROR: " .. tostring(payload.error.message))
  vim.schedule(function()
    if tostring(payload.error.message):match("Connection") then
      require("rummy.transport").reset_connection()
    end
    state.set_run_status(500)
    state.set_run_status_text(tostring(payload.error.message))
    local msg = state.get_model_display() .. " Error: " .. state.get_run_status_text()
    require("rummy.hud").show("✗ " .. msg)
    safe_echo(msg, "ErrorMsg")
    redraw_statusline()
  end)
end

M.handle_run_proposal = function(params)
  local run = params.run
  if run then state.set_current_run(run) end

  local proposed = params.proposed or {}
  for _, item in ipairs(proposed) do
    -- Server may send attributes as JSON string — parse it
    if type(item.attributes) == "string" then
      local ok, parsed = pcall(vim.json.decode, item.attributes)
      if ok then item.attributes = parsed end
    end
    require("rummy.resolve").process(run or state.get_current_run(), item)
  end

  if #proposed > 0 then
    vim.schedule(function()
      vim.notify(string.format("%s: %d proposal(s) to resolve", state.get_model_display(), #proposed), vim.log.levels.INFO)
      redraw_statusline()
    end)
  end
end

M.handle_notification = function(payload)
  local method = payload.method
  if not method then return end
  local params = payload.params or {}
  log("DISPATCH notification: method=" .. method)

  if method == "run/state" then M.handle_run_state(params)
  elseif method == "run/progress" then M.handle_run_progress(params)
  elseif method == "run/proposal" then M.handle_run_proposal(params)
  elseif method == "ui/render" then require("rummy.ui").render(params.text, params.append)
  elseif method == "ui/notify" then vim.notify(state.get_model_display() .. ": " .. tostring(params.text), params.level)
  end
end

return M
