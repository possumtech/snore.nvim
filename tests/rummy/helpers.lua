-- Shared test helpers for rummy UI tests.

local M = {}

-- Build a getRun detail shape with sensible defaults.
M.make_detail = function(overrides)
  local detail = {
    run = "test_run",
    turn = 1,
    status = "completed",
    last_user_prompt = "",
    last_summary = "",
    context = {
      telemetry = {},
      reasoning = {},
      content = {},
      history = {},
    },
  }
  if overrides then
    for k, v in pairs(overrides) do
      if k == "context" and type(v) == "table" then
        for ck, cv in pairs(v) do detail.context[ck] = cv end
      else
        detail[k] = v
      end
    end
  end
  return detail
end

-- Get the full text of the Rummy History buffer.
M.get_buffer_text = function()
  local bufnr = vim.fn.bufnr("Rummy History")
  if bufnr == -1 then return "" end
  return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
end

-- Get individual lines of the Rummy History buffer.
M.get_buffer_lines = function()
  local bufnr = vim.fn.bufnr("Rummy History")
  if bufnr == -1 then return {} end
  return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
end

return M
