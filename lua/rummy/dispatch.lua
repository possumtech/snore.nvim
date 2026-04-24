-- Response and notification routing.
-- Updates per-run state, triggers UI/HUD side effects.

local M = {}
local state = require("rummy.state")

local function log(msg)
  require("rummy.transport").log(msg)
end

local function redraw_statusline()
  -- `redrawstatus` without bang only redraws the current window. When
  -- the user is editing elsewhere while a run completes in a different
  -- window/tab, that window's statusline stays stale until something
  -- (e.g. a text selection) triggers a redraw. The bang form refreshes
  -- every window's statusline, and `redrawtabline` catches the tab's
  -- indicator as well.
  vim.cmd("redrawstatus! | redrawtabline")
end

local function safe_echo(text, hl)
  if #text > 70 then text = text:sub(1, 69) .. "…" end
  pcall(vim.api.nvim_echo, {{ text, hl or "None" }}, false, {})
end

-- ── Response handler ────────────────────────────────────────────────

M.handle_response = function(req_meta, result)
  local method = tostring(req_meta.method):upper()

  if method == "RUMMY/HELLO" then
    log("HELLO: project initialized (projectId=" .. tostring(result.projectId) .. ", rummyVersion=" .. tostring(result.rummyVersion) .. ")")
  elseif method == "GETMODELS" then
    state.set_available_models(result)
  elseif method == "DISCOVER" then
    log("DISCOVER: " .. vim.json.encode(result))
  elseif method == "GETRUNS" then
    -- Handled via per-request callback in resolve_run_then / RummyRuns
  elseif method == "GETRUN" then
    vim.schedule(function()
      if type(result) ~= "table" or not result.run then return end
      local run = result.run
      if result.model then state.set_run_model(run, result.model) end
      if result.status then state.set_run_status(run, result.status) end
      if result.turn then state.set_run_turn(run, result.turn) end
      redraw_statusline()
    end)
  elseif method == "GETCONSTRAINTS" then
    -- Handled via per-request callback in BufEnter / RummyFiles
  elseif method == "GETENTRIES" then
    vim.schedule(function()
      if type(result) ~= "table" then return end
      local visibility_map = { visible = "active", archived = "ignored" }
      local hud = require("rummy.hud")
      for _, entry in ipairs(result) do
        local vis = visibility_map[entry.visibility]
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
  elseif method == "SET" or method == "GET" or method == "RM"
      or method == "CP" or method == "MV" or method == "UPDATE"
      or method == "FILE/CONSTRAINT" or method == "FILE/DROP" then
    -- Fire-and-forget: side effects arrive as run/state notifications.
  elseif result.status and result.run then
    -- Generic status response for a specific run. No fallback if
    -- result.run is absent — we refuse to guess which run a status
    -- applies to.
    log("STATUS: " .. tostring(result.status) .. " run=" .. tostring(result.run))
    local run = result.run
    if type(result.status) == "number" then
      state.set_run_status(run, result.status)
      if result.turn then state.set_run_turn(run, result.turn) end
      vim.schedule(function()
        redraw_statusline()
        local run_tab = require("rummy.run_tab")
        if result.status >= 400 then
          local turn_id = result.turn or result.sequence
          local msg = string.format("Error %d (Turn %s)", result.status, tostring(turn_id))
          run_tab.append_history(run, {
            { scheme = "error", path = "error://" .. tostring(result.status), status = result.status, body = msg, turn = turn_id },
          })
          vim.notify(state.get_model_display(run) .. ": " .. msg, vim.log.levels.ERROR)
        end
        run_tab.update_status(run, result.status, result.turn)
        if type(result.status) == "number" and result.status >= 200 then
          run_tab.close_document(run)
        end
      end)
    end
  end
end

-- ── Notification handlers ───────────────────────────────────────────

M.handle_run_state = function(params)
  local run = params.run

  if params.turn ~= nil then state.set_run_turn(run, params.turn) end
  if params.status ~= nil then
    local current = state.get_run_status(run)
    if not (type(current) == "number" and current >= 200 and type(params.status) == "number" and params.status < 200) then
      state.set_run_status(run, params.status)
    end
  end

  if params.summary and params.summary ~= "" then
    state.set_run_status_text(run, params.summary)
  end

  local tel = params.telemetry or {}
  if tel.prompt_tokens ~= nil then
    state.set_run_tokens(run, tel.prompt_tokens, tel.completion_tokens or 0)
  end
  if tel.context_tokens ~= nil then
    state.set_turn_tokens(run, tel.context_tokens)
  end
  if tel.ceiling ~= nil then state.set_budget_ceiling(run, tel.ceiling) end
  if tel.token_usage ~= nil then state.set_budget_usage(run, tel.token_usage) end
  if tel.tokens_free ~= nil then state.set_budget_free(run, tel.tokens_free) end
  if tel.cost ~= nil then state.set_run_cost(run, tel.cost) end
  if tel.modelAlias and tel.modelAlias ~= "" then
    state.set_model_display(run, tel.modelAlias)
    state.set_run_model(run, tel.modelAlias)
  end
  if tel.context_size ~= nil then
    state.set_context_max(run, tel.context_size)
    if not state.get_context_effective(run) then state.set_context_effective(run, tel.context_size) end
  end

  local run_tab = require("rummy.run_tab")
  run_tab.append_history(run, params.history, params.summary)
  local terminal = type(params.status) == "number" and params.status >= 200
  if terminal then
    run_tab.close_document(run)
  end
  -- Winbar icon is only updated by run/progress; without this the tab
  -- shows ◉/◌ forever after a terminal state notification arrives.
  run_tab.update_status(run, params.status, params.turn)
  local hud = require("rummy.hud")
  hud.clear_all_virtual_text()
  redraw_statusline()

  if state.get_run_status_text(run) then
    hud.show("✓ " .. state.get_run_status_text(run))
    safe_echo(state.get_model_display(run) .. ": " .. state.get_run_status_text(run))
  end

  if not terminal then
    local history = params.history or {}
    for _, item in ipairs(history) do
      if type(item) == "table" then
        local attrs = item.attributes or {}
        local text = item.body or ""
        if attrs.action == "update" and text ~= "" then
          hud.show("◉ " .. text)
        end
      end
    end
  end
end

M.handle_run_progress = function(params)
  local run = params.run

  local model_info = (type(params.model) == "table") and params.model or {}
  local display = model_info.alias or model_info.actual
  if display and display ~= "" then
    state.set_model_display(run, tostring(display))
  end
  local status = params.status or "thinking"
  local seq = params.turn ~= nil and params.turn or params.sequence
  -- Don't let a progress notification overwrite a terminal status
  local current = state.get_run_status(run)
  if not (type(current) == "number" and current >= 200) then
    state.set_run_status(run, status)
  end
  if seq ~= nil then state.set_run_turn(run, seq) end

  if status == "thinking" and seq == 0 then
    state.set_run_status_text(run, nil)
  end

  local msg = state.get_model_display(run)
  if seq then msg = msg .. " [" .. tostring(seq) .. "]" end
  if status == "retrying" then
    msg = msg .. ": Retrying (protocol violation)…"
  elseif state.get_run_status_text(run) then
    msg = msg .. ": " .. state.get_run_status_text(run)
  else
    msg = msg .. ": …"
  end
  vim.schedule(function()
    safe_echo(msg, status == "retrying" and "WarningMsg" or nil)
    vim.cmd("redrawstatus! | redrawtabline")

    local hud = require("rummy.hud")
    local status_icon = ({ thinking = "◌", processing = "◉", retrying = "↻" })[status] or ""
    local vtext = status_icon .. " " .. state.get_model_display(run)
    if seq then vtext = vtext .. " [" .. tostring(seq) .. "]" end
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and state.is_project_file(vim.api.nvim_buf_get_name(buf)) then
        hud.set_virtual_text(buf, vtext)
      end
    end

    require("rummy.run_tab").update_status(run, status, seq)
  end)
end

M.handle_error = function(payload)
  log("ERROR: " .. tostring(payload.error.message))
  vim.schedule(function()
    if tostring(payload.error.message):match("Connection") then
      require("rummy.transport").reset_connection()
    end
    -- Transport-level errors aren't bound to a specific run. Show the
    -- error globally; don't stamp it onto some arbitrary run alias.
    local msg = "Rummy Error: " .. tostring(payload.error.message)
    require("rummy.hud").show("✗ " .. msg)
    safe_echo(msg, "ErrorMsg")
    redraw_statusline()
  end)
end

M.handle_run_proposal = function(params)
  local run = params.run
  if not run then
    log("PROPOSAL without run — dropping payload")
    return
  end

  local proposed = params.proposed or {}
  for _, item in ipairs(proposed) do
    if type(item.attributes) == "string" then
      local ok, parsed = pcall(vim.json.decode, item.attributes)
      if ok then item.attributes = parsed end
    end
  end
  -- Append proposal entries to the waterfall so they're visible
  if #proposed > 0 then
    require("rummy.run_tab").append_history(run, proposed)
  end
  for _, item in ipairs(proposed) do
    require("rummy.resolve").process(run, item)
  end

  if #proposed > 0 then
    vim.schedule(function()
      vim.notify(string.format("%s: %d proposal(s) to resolve", state.get_model_display(run), #proposed), vim.log.levels.INFO)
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
  elseif method == "ui/render" then log("ui/render: " .. tostring(params.text))
  elseif method == "ui/notify" then vim.notify(state.get_model_display() .. ": " .. tostring(params.text), params.level)
  end
end

return M
