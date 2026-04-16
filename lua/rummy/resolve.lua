-- Proposed item resolution with serialized prompt queue.
--
-- Server sends proposed[] items in run/state. Each item needs user confirmation
-- (or auto-accept via yolo). Multiple items arriving at once must serialize
-- their prompts — concurrent vim.ui.input/select is undefined behavior.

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
  local res = { path = path, action = action }
  if extra then for k, v in pairs(extra) do res[k] = v end end
  require("rummy.client").send("run/resolve", { run = run, resolution = res })
end

-- ── Tool handlers ───────────────────────────────────────────────────

local function handle_write(run, path, meta)
  require("rummy.diff").push({
    key = path,
    tool = meta._tool,
    file = meta.file or "",
    patch = meta.patch,
    run = run,
  })
end

local function handle_delete(run, path, meta)
  local target = meta.path or ""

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
  local from = meta.from or ""
  local to = meta.to or ""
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
  local command = meta.command or ""
  if command == "" then
    send_resolve(run, path, "reject", { output = "empty command" })
    return
  end

  local function execute_async(done)
    vim.system({ "sh", "-c", command }, { text = true }, function(result)
      vim.schedule(function()
        local output = (result.stdout or "") .. (result.stderr or "")
        if require("rummy.diff").is_yolo() then
          send_resolve(run, path, "accept", { output = output })
          if done then done() end
          return
        end
        local preview = output:sub(1, 200)
        if #output > 200 then preview = preview .. "..." end
        vim.ui.input({
          prompt = get_display() .. " [" .. tool .. "] output: " .. preview:gsub("\n", " ") .. " [Enter=send / ESC=withhold]: ",
        }, function(confirm)
          if confirm == nil then
            send_resolve(run, path, "reject")
          else
            send_resolve(run, path, "accept", { output = output })
          end
          if done then done() end
        end)
      end)
    end)
  end

  if require("rummy.diff").is_yolo() then
    execute_async(nil)
    return
  end

  enqueue(function(done)
    vim.ui.input({
      prompt = get_display() .. " [" .. tool .. "]: " .. command .. " [Enter=allow / ESC=deny]: ",
    }, function(input)
      if input == nil then
        send_resolve(run, path, "reject")
        done()
      else
        execute_async(done)
      end
    end)
  end)
end

local function handle_ask_user(run, path, meta)
  local question = meta.question or "?"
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
  local tool = item.type or path:match("^(.-)://") or ""
  local meta = item.attributes or {}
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
