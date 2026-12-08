-- Ortak yan panel davranışları. Panel eklentisi kendi render'ını yönetir.
local M = { position = "right" }

function M.toggle_width(win, minimum)
  win = win or vim.api.nvim_get_current_win()
  if not vim.api.nvim_win_is_valid(win) then return end
  local saved = vim.w[win].sidebar_narrow_width
  if saved then
    vim.api.nvim_win_set_width(win, saved)
    vim.w[win].sidebar_narrow_width = nil
    return
  end
  local width = vim.api.nvim_win_get_width(win)
  local longest = math.max(width, minimum or 0)
  for _, line in ipairs(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)) do
    longest = math.max(longest, vim.fn.strdisplaywidth(line) + 1)
  end
  vim.api.nvim_win_set_width(win, math.min(longest, math.max(width, vim.o.columns - 20)))
  if vim.api.nvim_win_get_width(win) > width then vim.w[win].sidebar_narrow_width = width end
end

function M.text_search(buf)
  for _, key in ipairs({ "/", "." }) do
    vim.keymap.set("n", key, "/", { buffer = buf, silent = true, desc = "Metin ara" })
  end
end

function M.setup_buffer(buf)
  M.text_search(buf)
  vim.keymap.set("n", "e", function() M.toggle_width() end,
    { buffer = buf, silent = true, desc = "Panel genişliğini değiştir" })
end

return M
