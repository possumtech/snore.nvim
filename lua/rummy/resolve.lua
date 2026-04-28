-- Proposed item resolution with serialized prompt queue.
--
-- Proposed entries arrive via the run/changed pulse + getEntries
-- reconcile; dispatch routes each here once (deduped via the
-- pending_proposals set in state.lua). Each item needs user
-- confirmation — or auto-accept via yolo. Multiple items arriving at
-- once must serialize their prompts; concurrent vim.ui.input/select is
-- undefined behavior.

local M = {}

local queue = {}    -- { fn, ... } — pending prompt functions
local active = false -- true while a prompt is waiting for user input

local function drain()
  if active or #queue == 0 then return end
  active = true
  local fn = table.remove(queue, 1)
  fn(function()
    active = false
    vim.schedule(drain)
  end)
end

local function enqueue(fn)
  table.insert(queue, fn)
  vim.schedule(drain)
end

local function should_auto_accept()
  return require("rummy.diff").is_yolo()
end

local function get_display()
  return require("rummy.client").get_model_display()
end

local function send_resolve(run, path, action, extra)
  local state_map = { accept = "resolved", reject = "cancelled", error = "failed" }
  local params = { run = run, path = path, state = state_map[action] or "cancelled" }
  if extra and extra.output then params.body = extra.output end
  require("rummy.client").send("set", params)
  -- Eager UX: drop the pending mark so the '?' glyph reverts now,
  -- without waiting for the next pulse to deliver the resolved entry.
  require("rummy.state").clear_pending_proposal(run, path)
end

-- ── Tool handlers ───────────────────────────────────────────────────

local function handle_write(run, path, meta)
  if not meta.path then
    error("set proposal missing attributes.path: " .. tostring(path))
  end
  require("rummy.diff").push({
    key = path,
    tool = meta._tool,
    file = meta.path,
    patch = meta.patch,
    run = run,
  })
end

local function handle_delete(run, path, meta)
  if not meta.path then
    error("rm proposal missing attributes.path: " .. tostring(path))
  end
  local target = meta.path

  if should_auto_accept() then
    local abs = vim.fn.fnamemodify(target, ":p")
    if vim.fn.filereadable(abs) == 1 then
      vim.fn.delete(abs)
      send_resolve(run, path, "accept")
      vim.schedule(function() require("rummy.client").notify("Deleted " .. target) end)
    else
      send_resolve(run, path, "reject", { output = "file not found" })
    end
    return
  end

  enqueue(function(done)
    vim.ui.input({
      prompt = get_display() .. " [delete]: " .. target .. " [Enter=allow / ESC=deny]: ",
    }, function(input)
      if input == nil then
        send_resolve(run, path, "reject")
      else
        local abs = vim.fn.fnamemodify(target, ":p")
        if vim.fn.filereadable(abs) == 1 then
          vim.fn.delete(abs)
          send_resolve(run, path, "accept")
        else
          send_resolve(run, path, "reject", { output = "file not found" })
        end
      end
      done()
    end)
  end)
end

local function handle_move_copy(run, path, meta)
  if not meta.from or not meta.to then
    error("mv/cp proposal missing attributes.from or attributes.to: " .. tostring(path))
  end
  local from = meta.from
  local to = meta.to
  local is_move = meta.isMove
  local label = is_move and "move" or "copy"

  local function do_op()
    local abs_from = vim.fn.fnamemodify(from, ":p")
    local abs_to = vim.fn.fnamemodify(to, ":p")
    if vim.fn.filereadable(abs_from) ~= 1 then
      send_resolve(run, path, "reject", { output = "source not found" })
      return
    end
    vim.fn.mkdir(vim.fn.fnamemodify(abs_to, ":h"), "p")
    local content = vim.fn.readfile(abs_from)
    if vim.fn.writefile(content, abs_to) ~= 0 then
      send_resolve(run, path, "reject", { output = "write failed" })
      return
    end
    if is_move then vim.fn.delete(abs_from) end
    send_resolve(run, path, "accept")
    vim.schedule(function() require("rummy.client").notify(label .. ": " .. from .. " → " .. to) end)
  end

  if should_auto_accept() then
    do_op()
    return
  end

  enqueue(function(done)
    vim.ui.input({
      prompt = get_display() .. " [" .. label .. "]: " .. from .. " → " .. to .. " [Enter=allow / ESC=deny]: ",
    }, function(input)
      if input == nil then send_resolve(run, path, "reject") else do_op() end
      done()
    end)
  end)
end

local function handle_command(run, path, meta, tool)
  if not meta.command or meta.command == "" then
    error("sh/env proposal missing attributes.command: " .. tostring(path))
  end
  local command = meta.command

  local function start_stream()
    send_resolve(run, path, "accept")
    require("rummy.stream").create(run, path, command)
  end

  if should_auto_accept() then
    start_stream()
    return
  end

  enqueue(function(done)
    vim.ui.select(
      { "Run & Send", "Run & Discard", "Reject" },
      { prompt = get_display() .. " [" .. tool .. "]: " .. command },
      function(choice)
        if choice == "Run & Send" then
          start_stream()
        elseif choice == "Run & Discard" then
          send_resolve(run, path, "reject")
          -- Still run locally, just don't stream to server
          vim.fn.jobstart({ "sh", "-c", command }, {
            on_exit = function(_, code)
              vim.schedule(function()
                require("rummy.hud").show((code == 0 and "✓" or "✗") .. " " .. command:sub(1, 40) .. " (discarded)")
              end)
            end,
          })
        else
          send_resolve(run, path, "reject")
        end
        done()
      end
    )
  end)
end

local function handle_ask_user(run, path, meta)
  if not meta.question then
    error("ask_user proposal missing attributes.question: " .. tostring(path))
  end
  local question = meta.question
  local options = {}
  if type(meta.options) == "table" then
    for _, opt in ipairs(meta.options) do
      if type(opt) == "table" and opt.label then
        if not opt.label:match("^Other") then table.insert(options, opt.label) end
      elseif type(opt) == "string" then
        if not opt:match("^Other") then table.insert(options, opt) end
      end
    end
  end

  if #options == 0 then
    -- No options — just ask the question, free response
    enqueue(function(done)
      vim.ui.input({ prompt = get_display() .. ": " .. question .. " " }, function(input)
        if input then send_resolve(run, path, "accept", { output = input }) end
        done()
      end)
    end)
    return
  end

  table.insert(options, "Other - Free Response")

  enqueue(function(done)
    vim.ui.select(options, {
      prompt = get_display() .. ": " .. question,
    }, function(choice)
      if not choice then
        done()
        return
      end
      if choice:match("^Other") then
        vim.ui.input({ prompt = get_display() .. ": " }, function(input)
          if input then send_resolve(run, path, "accept", { output = input }) end
          done()
        end)
      else
        send_resolve(run, path, "accept", { output = choice })
        done()
      end
    end)
  end)
end

-- ── Public API ──────────────────────────────────────────────────────

M.process = function(run, item)
  local path = item.path or ""
  local meta = item.attributes or {}
  -- Proposals live at log://turn_N/action/slug; the action attribute is
  -- stored on the entry by the server.
  local tool = meta.action or ""
  meta._tool = tool

  if tool == "set" then
    handle_write(run, path, meta)
  elseif tool == "rm" then
    handle_delete(run, path, meta)
  elseif tool == "mv" or tool == "cp" then
    handle_move_copy(run, path, meta)
  elseif tool == "env" or tool == "sh" then
    handle_command(run, path, meta, tool)
  elseif tool == "ask_user" then
    handle_ask_user(run, path, meta)
  end
end

M.abort = function()
  queue = {}
  active = false
end

return M
