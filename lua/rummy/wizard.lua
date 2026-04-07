local M = {}
local client = require("rummy.client")

local enchanted = {} -- buf -> { mode, augroup, run, model_set }

-- Send an act for this wizard's run
local function wizard_send(prompt, path, buf)
  local state = enchanted[buf]
  if not state or not state.model then return end

  local params = {
    prompt = prompt,
    model = state.model,
  }
  if state.run then params.run = state.run end
  client.send("act", params, false, function(result)
    if result.run and not state.run then
      state.run = result.run
    end
  end)
end

M.is_enchanted = function(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  return enchanted[buf] ~= nil
end

-- Auto-accept edits targeting an enchanted file
M.should_auto_accept = function(file)
  if not file or file == "" then return false end
  local norm = file:gsub("^%./", "")
  for buf, _ in pairs(enchanted) do
    if vim.api.nvim_buf_is_valid(buf) then
      local name = client.get_relative_path(vim.api.nvim_buf_get_name(buf))
      if name == norm or name == file then return true end
      -- Fallback: compare absolute paths
      local abs_finding = vim.fn.fnamemodify(file, ":p")
      local abs_buf = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p")
      if abs_finding == abs_buf then return true end
    end
  end
  return false
end

local function get_rel_path(buf)
  return client.get_relative_path(vim.api.nvim_buf_get_name(buf))
end

local function buf_lines(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

-- ── Chat handler ──────────────────────────────────────────────────────

local function handle_chat(buf)
  local lines = buf_lines(buf)
  local path = get_rel_path(buf)

  -- Find :AI/chat line
  local chat_line = nil
  local chat_topic = nil
  for i, line in ipairs(lines) do
    local topic = line:match("^:AI/chat%s*(.*)")
    if topic then
      chat_line = i
      chat_topic = topic
      break
    end
  end
  if not chat_line then return end

  -- Find the last >> line (user turn)
  local last_user_line = nil
  for i = #lines, 1, -1 do
    if lines[i]:match("^>> ") then
      last_user_line = i
      break
    end
  end

  -- First turn: no >> lines yet — prefix the topic and re-save
  if not last_user_line and chat_topic and chat_topic ~= "" then
    vim.api.nvim_buf_set_lines(buf, chat_line, #lines, false, { ">> " .. chat_topic })
    vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
    local prompt = string.format(
      'The file %s is a conversation document. The first line is :AI/chat. '
      .. 'User messages are prefixed with ">> ". '
      .. 'Append your reply to the end of the file. Keep your response natural and conversational.',
      path
    )
    wizard_send(prompt, path, buf)
    return
  end

  -- Subsequent turns: fire if the last >> line has no model content after it
  if last_user_line then
    local has_model_response_after = false
    for i = last_user_line + 1, #lines do
      if lines[i] ~= "" and not lines[i]:match("^>> ") then
        has_model_response_after = true
        break
      end
    end
    if not has_model_response_after then
      local prompt = string.format(
        'The file %s is an ongoing conversation document. '
        .. 'User messages are prefixed with ">> ". '
        .. 'Respond to the user\'s most recent message by appending your reply to the end of the file.',
        path
      )
      wizard_send(prompt, path, buf)
    end
  end
end

-- ── FIM handler ───────────────────────────────────────────────────────

local function handle_fim(buf)
  local lines = buf_lines(buf)
  local path = get_rel_path(buf)
  local total = #lines

  local selections = {}
  for i, line in ipairs(lines) do
    local hint = line:match(":AI%[(.-)%]")
    if hint then
      -- Context window: 3 lines above and below the marker
      local first = math.max(1, i - 3)
      local last = math.min(total, i + 3)
      local context_lines = {}
      for j = first, last do
        table.insert(context_lines, lines[j])
      end
      local selection = string.format(
        '<selection file="%s" first_row="%d" first_col="1" final_row="%d" final_col="%d">\n%s\n</selection>',
        path, first, last, #lines[last], table.concat(context_lines, "\n")
      )
      local desc = hint == "" and "complete this based on surrounding context" or hint
      table.insert(selections, selection .. "\nReplace `:AI[" .. hint .. "]` with: " .. desc)
    end
  end

  if #selections == 0 then return end

  local prompt = "Edit " .. path .. ". "
    .. "Find each `:AI[hint]` marker and replace it with the described content. "
    .. "Empty hints mean infer from context.\n\n"
    .. table.concat(selections, "\n\n")

  wizard_send(prompt, path, buf)
end

-- ── Post-edit hook: inject >> after model response ──────────────────

M.on_edit_accepted = function(file)
  for buf, state in pairs(enchanted) do
    if not vim.api.nvim_buf_is_valid(buf) then goto continue end
    local name = client.get_relative_path(vim.api.nvim_buf_get_name(buf))
    if name ~= file then goto continue end

    if state.mode == "chat" then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("edit!")
        local last = vim.api.nvim_buf_line_count(buf)
        vim.api.nvim_buf_set_lines(buf, last, last, false, { "", ">> " })
        local new_last = vim.api.nvim_buf_line_count(buf)
        vim.api.nvim_win_set_cursor(0, { new_last, 3 })
      end)

      -- Wizard toast
      local lines = buf_lines(buf)
      local response_preview = ""
      for i = #lines, 1, -1 do
        if lines[i]:match("^>> ") then break end
        if lines[i] ~= "" then
          response_preview = lines[i]
          break
        end
      end
      if response_preview ~= "" then
        local preview = response_preview:sub(1, 120)
        require("rummy.hud").show("🧙 " .. preview, "Wizard")
      end
    end

    ::continue::
  end
end

-- ── Summon / Dismiss ──────────────────────────────────────────────────

M.summon = function()
  local buf = vim.api.nvim_get_current_buf()
  local bufname = vim.api.nvim_buf_get_name(buf)

  -- Guard: must be a real, named file buffer
  if bufname == "" or vim.bo[buf].buftype ~= "" then
    client.notify("Wizard requires a saved file buffer", vim.log.levels.WARN)
    return
  end

  if enchanted[buf] then
    client.notify("🧙 Already summoned on this buffer")
    return
  end

  -- Detect mode from buffer content
  local lines = buf_lines(buf)
  local mode = nil
  for _, line in ipairs(lines) do
    if line:match("^:AI/chat") then mode = "chat"; break end
    if line:match(":AI%[") then mode = "fim"; break end
  end

  if not mode then
    for _, line in ipairs(lines) do
      if line:match("^%s*%- %[ %]") then mode = "fim"; break end
    end
  end

  if not mode then mode = "fim" end

  require("rummy.commands").pick_model_then(function(model_alias)
    client.mark_interacted()

    local path = get_rel_path(buf)
    client.send("get", { path = path, persist = true })

    -- pick_model_then already created a run via startRun
    -- Wait for it (max 3s), then fire first turn
    local retries = 0
    local function try_fire()
      local run = client.get_current_run()
      if run then
        local st = enchanted[buf]
        if st then
          st.run = run
          vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
        end
      elseif retries < 30 then
        retries = retries + 1
        vim.defer_fn(try_fire, 100)
      else
        client.notify("Wizard: run creation timed out", vim.log.levels.ERROR)
      end
    end
    try_fire()

    local group = vim.api.nvim_create_augroup("RummyWizard_" .. buf, { clear = true })
    vim.api.nvim_create_autocmd("BufWritePost", {
      group = group,
      buffer = buf,
      callback = function()
        local current_lines = buf_lines(buf)
        local has_chat = false
        local has_fim = false
        for _, line in ipairs(current_lines) do
          if line:match("^:AI/chat") then has_chat = true; break end
          if line:match(":AI%[") then has_fim = true end
        end

        if has_chat then
          handle_chat(buf)
        elseif has_fim then
          handle_fim(buf)
        end
      end,
    })

    enchanted[buf] = {
      mode = mode,
      augroup = group,
      model = model_alias,
    }
    client.notify("🧙 Wizard summoned")
    vim.cmd("redrawstatus")
  end)
end

M.dismiss = function()
  local buf = vim.api.nvim_get_current_buf()
  local state = enchanted[buf]
  if not state then
    client.notify("No wizard on this buffer")
    return
  end

  vim.api.nvim_del_augroup_by_id(state.augroup)
  enchanted[buf] = nil
  client.notify("🧙 Wizard dismissed")
  vim.cmd("redrawstatus")
end

return M
