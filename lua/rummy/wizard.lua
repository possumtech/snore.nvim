local M = {}
local client = require("rummy.client")

local enchanted = {} -- buf -> { mode, augroup, name, run, model_set }
local wizard_counter = 0

-- Send an act for this wizard's run
local function wizard_send(prompt, path, buf)
  local state = enchanted[buf]
  if not state or not state.model_set then return end

  local params = { prompt = prompt, activeFiles = { path } }
  if state.run then params.run = state.run end
  local m = client.consume_selected_model()
  if m then params.model = m end
  client.send("act", params)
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
      .. 'Respond to the user\'s message by appending your reply to the end of the file using <edit>. '
      .. 'Keep your response natural and conversational.',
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
        .. 'Respond to the user\'s most recent message by appending your reply to the end of the file using <edit>.',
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
      wizard_send(prompt, path, buf)
      return -- one marker per save
    end
  end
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

  -- Fetch models and present picker immediately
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

  local options = {}
  for _, m in ipairs(models) do
    table.insert(options, m.display or m.alias or m.actual)
  end

  vim.ui.select(options, { prompt = "🧙 Select Model:" }, function(choice)
    if not choice then return end

    wizard_counter = wizard_counter + 1
    local wizard_name = "wizard_" .. wizard_counter

    -- Pre-create the server run so statusbar lights up immediately
    client.set_selected_model(choice)
    client.set_current_run(wizard_name)
    client.mark_interacted()

    local path = get_rel_path(buf)

    client._startrun_callback = function(server_alias)
      client._rename_callback = function(new_name)
        local st = enchanted[buf]
        if st then
          st.run = new_name
          vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
        end
      end
      client.send("run/rename", { run = server_alias, name = wizard_name })
    end
    client.send("startRun", { model = choice, type = "act" })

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
      name = wizard_name,
      model_set = true,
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
