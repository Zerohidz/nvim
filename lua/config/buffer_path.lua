local M = {}

-- A CodeDiff pane can hold a snapshot while still referring to a real file path.
function M.diff_file(session, buf)
  if buf == session.original_bufnr then
    return session.original, "original"
  end
  if buf == session.modified_bufnr then
    return session.modified, "modified"
  end
  if buf == session.result_bufnr then
    return session.modified, "result"
  end
end

function M.expand(modifiers)
  local lifecycle = package.loaded["codediff.ui.lifecycle"]
  local session = lifecycle and lifecycle.get_session(vim.api.nvim_get_current_tabpage())
  if session then
    local file = M.diff_file(session, vim.api.nvim_get_current_buf())
    if file and file.absolute and file.absolute ~= "" then
      return vim.fn.fnamemodify(file.absolute, modifiers)
    end
  end
  return vim.fn.expand("%" .. modifiers)
end

return M
