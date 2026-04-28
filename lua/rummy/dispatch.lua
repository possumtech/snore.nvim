-- Response and notification routing.
-- Pulse-driven: server emits content-free run/changed; client reconciles
-- via getEntries(since=last_seen_id). State is rebuilt from the entry
-- stream — never from typed payloads.

local M = {}
local state = require("rummy.state")

local TERMINAL_STATUSES = { [200]=true, [204]=true, [413]=true, [422]=true, [499]=true, [500]=true }

-- Schemes the waterfall renders. Everything else is silently dropped at
-- merge time so internal plumbing (user/assistant/known/unknown/etc.)
-- doesn't pollute the transcript.
local VISIBLE_SCHEMES = { log=true, update=true, ["error"]=true, ["ask_user"]=true }

-- Per-alias debounce timers for run/changed pulses.
local pulse_timers = {}
local PULSE_DEBOUNCE_MS = 75

local function log(msg)
  require("rummy.transport").log(msg)
end

local function redraw_statusline()
  vim.cmd("redrawstatus! | redrawtabline")
end

local function safe_echo(text, hl)
  if #text > 70 then text = text:sub(1, 69) .. "…" end
  pcall(vim.api.nvim_echo, {{ text, hl or "None" }}, false, {})
end

local function entry_scheme(entry)
  if not entry.path then return nil end
  return entry.path:match("^([^:]+)://")
end

local function is_visible(entry)
  local scheme = entry_scheme(entry)
  return scheme and VISIBLE_SCHEMES[scheme] == true
end

-- ── Entry merge (the heart of the new protocol) ─────────────────────

-- Apply telemetry/status side-effects from a single entry. update://
-- carries the run's current summary + (when terminal) the final status
-- code in attributes.status.
local function apply_entry_to_state(alias, entry)
  local attrs = entry.attributes or {}
  local scheme = entry_scheme(entry)

  if scheme == "update" then
    if entry.body and entry.body ~= "" then
      state.set_run_status_text(alias, entry.body)
    end
    if type(attrs.status) == "number" then
      state.set_run_status(alias, attrs.status)
    end
  end

  if attrs.modelAlias and attrs.modelAlias ~= "" then
    state.set_model_display(alias, tostring(attrs.modelAlias))
    state.set_run_model(alias, tostring(attrs.modelAlias))
  end
  if type(attrs.cost) == "number" then state.set_run_cost(alias, attrs.cost) end
  if type(attrs.prompt_tokens) == "number" then
    local _, out = state.get_run_tokens(alias)
    state.set_run_tokens(alias, attrs.prompt_tokens, out or 0)
  end
  if type(attrs.completion_tokens) == "number" then
    local inn, _ = state.get_run_tokens(alias)
    state.set_run_tokens(alias, inn or 0, attrs.completion_tokens)
  end
  if type(entry.turn) == "number" then
    state.set_run_turn(alias, entry.turn)
  end

  -- A resolved/cancelled/failed entry at a path we had marked pending
  -- means the user (or yolo) has acted — clear it so the glyph reverts.
  if entry.state == "resolved" or entry.state == "cancelled" or entry.state == "failed" then
    state.clear_pending_proposal(alias, entry.path)
  end
end

-- Route a freshly-arrived proposed entry to the resolver (with dedupe
-- against re-fetches by tracking pending paths in state).
local function maybe_route_proposal(alias, entry)
  if entry.state ~= "proposed" then return end
  if state.has_pending_proposal(alias, entry.path) then return end
  state.add_pending_proposal(alias, entry.path)

  -- attributes can arrive as a JSON-encoded string from the server.
  if type(entry.attributes) == "string" then
    local ok, parsed = pcall(vim.json.decode, entry.attributes)
    if ok then entry.attributes = parsed end
  end
  require("rummy.resolve").process(alias, entry)
end

local function check_terminal(alias)
  local status = state.get_run_status(alias)
  if type(status) == "number" and TERMINAL_STATUSES[status] then
    require("rummy.run_tab").close_document(alias)
  end
end

local function merge_entries(alias, entries)
  if not entries or #entries == 0 then return end

  local visible = {}
  for _, entry in ipairs(entries) do
    state.advance_since(alias, entry.id)
    apply_entry_to_state(alias, entry)
    maybe_route_proposal(alias, entry)
    if is_visible(entry) then table.insert(visible, entry) end
  end

  local run_tab = require("rummy.run_tab")
  if #visible > 0 then run_tab.append_history(alias, visible) end
  run_tab.update_status(alias)
  check_terminal(alias)

  local hud = require("rummy.hud")
  hud.clear_all_virtual_text()
  if state.get_run_status_text(alias) then
    hud.show("◉ " .. state.get_run_status_text(alias))
  end
  redraw_statusline()
end

-- ── Pulse handler ────────────────────────────────────────────────────

local function fire_reconcile(alias)
  pulse_timers[alias] = nil
  local since = state.get_since(alias)
  require("rummy.transport").send("getEntries", {
    run = alias,
    pattern = "**",
    since = since,
    limit = 500,
  }, false, function(result)
    if type(result) ~= "table" then return end
    merge_entries(alias, result)
  end)
end

M.handle_run_changed = function(params)
  local alias = params.run
  if not alias then return end

  -- Debounce per-alias: a burst of pulses (e.g. multi-entry turn write)
  -- collapses to one getEntries round-trip.
  if pulse_timers[alias] then
    pcall(vim.fn.timer_stop, pulse_timers[alias])
  end
  pulse_timers[alias] = vim.fn.timer_start(PULSE_DEBOUNCE_MS, function()
    vim.schedule(function() fire_reconcile(alias) end)
  end)
end

M.handle_stream_cancelled = function(params)
  if not params.path then return end
  require("rummy.stream").abort(params.path)
end

-- ── Response handler ────────────────────────────────────────────────

M.handle_response = function(req_meta, result)
  local method = tostring(req_meta.method):upper()

  if method == "RUMMY/HELLO" then
    log("HELLO: project initialized (projectId=" .. tostring(result.projectId) .. ", rummyVersion=" .. tostring(result.rummyVersion) .. ")")
  elseif method == "GETMODELS" then
    state.set_available_models(result)
  elseif method == "GETRUNS" then
    -- Handled via per-request callback in resolve_run_then / RummyRuns
  elseif method == "GETRUN" then
    -- Initial transcript hydration on tab open. Snapshot may include
    -- an entries list; merge it through the same path as a pulse so
    -- state, dedupe, and rendering stay coherent.
    vim.schedule(function()
      if type(result) ~= "table" or not result.run then return end
      local alias = result.run
      if result.model then state.set_run_model(alias, result.model) end
      if result.status then state.set_run_status(alias, result.status) end
      if result.turn then state.set_run_turn(alias, result.turn) end
      local entries = result.context and result.context.history
      if type(entries) == "table" then merge_entries(alias, entries) end
      redraw_statusline()
    end)
  elseif method == "GETCONSTRAINTS" then
    -- Handled via per-request callback in BufEnter / RummyFiles
  elseif method == "GETENTRIES" then
    -- Browse-mode (no since) responses: mark project-file visibility
    -- on any file:// or bare-path entries. Since-mode reconciles flow
    -- through the pulse callback and don't reach here.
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
  end
end

-- ── Notification dispatch ────────────────────────────────────────────

M.handle_error = function(payload)
  log("ERROR: " .. tostring(payload.error.message))
  vim.schedule(function()
    if tostring(payload.error.message):match("Connection") then
      require("rummy.transport").reset_connection()
    end
    local msg = "Rummy Error: " .. tostring(payload.error.message)
    require("rummy.hud").show("✗ " .. msg)
    safe_echo(msg, "ErrorMsg")
    redraw_statusline()
  end)
end

M.handle_notification = function(payload)
  local method = payload.method
  if not method then return end
  local params = payload.params or {}
  log("DISPATCH notification: method=" .. method)

  if method == "run/changed" then M.handle_run_changed(params)
  elseif method == "stream/cancelled" then M.handle_stream_cancelled(params)
  elseif method == "ui/render" then log("ui/render: " .. tostring(params.text))
  elseif method == "ui/notify" then
    local who = params.run and state.get_model_display(params.run) or "Rummy"
    vim.notify(who .. ": " .. tostring(params.text), params.level)
  end
end

return M
