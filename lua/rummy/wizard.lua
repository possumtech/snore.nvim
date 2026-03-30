local M = {}
local client = require("rummy.client")

local enchanted = {} -- buf -> { mode = "chat"|"fim", augroup = id }
local wizard_counter = 0

-- Send an act through the model selection gate
local function wizard_send(prompt, path)
  local run = client.get_current_run()
  local model = client.consume_selected_model()

  local function do_send()
    local params = { prompt = prompt, activeFiles = { path } }
    params.run = client.get_current_run()
    local m = client.consume_selected_model()
    if m then params.model = m end
    client.send("act", params)
  end

  if run and not model then
    do_send()
    return
  end

  -- No run — need model selection first
  local models = client.get_available_models()
  if #models == 0 then
    client.send("getModels", {})
    vim.wait(3000, function() return #client.get_available_models() > 0 end, 50)
    models = client.get_available_models()
  end
  if #models == 0 then
    client.notify("No models available. Try RummyInit first.", vim.log.levels.WARN)
    return
  end

  if model then
    client.set_selected_model(model)
    do_send()
    return
  end

  local options = {}
  for _, m in ipairs(models) do
    table.insert(options, m.display or m.alias or m.actual)
  end
  vim.ui.select(options, { prompt = "🧙 Select Model:" }, function(choice)
    if not choice then return end
    client.set_selected_model(choice)
    do_send()
  end)
end

M.is_enchanted = function(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  return enchanted[buf] ~= nil
end

-- Auto-accept edits targeting an enchanted file
M.should_auto_accept = function(file)
  for buf, _ in pairs(enchanted) do
    if vim.api.nvim_buf_is_valid(buf) then
      local name = client.get_relative_path(vim.api.nvim_buf_get_name(buf))
      if name == file then return true end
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
    -- Re-read after write
    local prompt = string.format(
      'The file %s is a conversation document. The first line is :AI/chat. '
      .. 'User messages are prefixed with ">> ". '
      .. 'Respond to the user\'s message by appending your reply to the end of the file using <edit>. '
      .. 'Do not prefix your response with ">> " — only user messages use that prefix. '
      .. 'Keep your response natural and conversational.',
      path
    )
    wizard_send(prompt, path)
    return
  end

  -- Subsequent turns: check if last >> line has content after it
  -- If the last non-empty line is a >> line, the user just typed — fire
  if last_user_line then
    -- Check if there's model content after the last >> line
    local has_model_response_after = false
    for i = last_user_line + 1, #lines do
      if lines[i] ~= "" and not lines[i]:match("^>> ") then
        has_model_response_after = true
        break
      end
    end
    -- Only fire if the user's >> line is the last substantive content
    if not has_model_response_after then
      local prompt = string.format(
        'The file %s is an ongoing conversation document. '
        .. 'User messages are prefixed with ">> ". '
        .. 'Respond to the user\'s most recent message by appending your reply to the end of the file using <edit>. '
        .. 'Do not prefix your response with ">> ".',
        path
      )
      wizard_send(prompt, path)
    end
  end
end

-- ── FIM handler ───────────────────────────────────────────────────────

local function handle_fim(buf)
  local lines = buf_lines(buf)
  local path = get_rel_path(buf)

  for i, line in ipairs(lines) do
    local hint = line:match(":AI%[(.-)%]")
    if hint then
      local prompt
      if hint == "" then
        prompt = string.format(
          'The file %s contains a fill-in marker `:AI[]` at line %d. '
          .. 'Replace the marker with appropriate content using <edit>. '
          .. 'Infer what belongs there from the surrounding context. '
          .. 'Replace only the marker text, preserving everything else.',
          path, i
        )
      else
        prompt = string.format(
          'The file %s contains a fill-in marker `:AI[%s]` at line %d. '
          .. 'Replace the marker with appropriate content using <edit>. '
          .. 'The hint describes what should be generated: "%s". '
          .. 'Match the surrounding code style and context. Replace only the marker text.',
          path, hint, i, hint
        )
      end
      wizard_send(prompt, path)
      return -- one marker per save
    end
  end
end

-- ── Post-edit hook: inject >> after model response ────────────────────

M.on_edit_accepted = function(file)
  for buf, state in pairs(enchanted) do
    if not vim.api.nvim_buf_is_valid(buf) then goto continue end
    local name = client.get_relative_path(vim.api.nvim_buf_get_name(buf))
    if name ~= file then goto continue end

    if state.mode == "chat" then
      -- Reload buffer from disk, append >> prompt
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("edit!")
        local last = vim.api.nvim_buf_line_count(buf)
        vim.api.nvim_buf_set_lines(buf, last, last, false, { "", ">> " })
        local new_last = vim.api.nvim_buf_line_count(buf)
        vim.api.nvim_win_set_cursor(0, { new_last, 3 })
        -- Don't auto-save — user types next, then saves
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
    -- Check for - [ ] tasks
    for _, line in ipairs(lines) do
      if line:match("^%s*%- %[ %]") then mode = "fim"; break end
    end
  end

  if not mode then mode = "fim" end -- default: scan for markers on save

  local group = vim.api.nvim_create_augroup("RummyWizard_" .. buf, { clear = true })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    buffer = buf,
    callback = function()
      -- Re-scan for mode each save (chat line might be added later)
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

  enchanted[buf] = { mode = mode, augroup = group }
  client.notify("🧙 Wizard summoned (" .. mode .. ")")
  vim.cmd("redrawstatus")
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
