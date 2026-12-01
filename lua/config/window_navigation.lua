local M = {}

function M.move(key, direction)
  local target = vim.fn.winnr(key)
  if target ~= vim.fn.winnr() then
    if vim.fn.mode():sub(1, 1) == "t" then
      vim.cmd.stopinsert()
    end
    vim.api.nvim_set_current_win(vim.fn.win_getid(target))
  elseif vim.fn.has("mac") == 1 then
    local yabai = vim.fn.exepath("yabai")
    if yabai == "" and vim.fn.executable("/opt/homebrew/bin/yabai") == 1 then
      yabai = "/opt/homebrew/bin/yabai"
    end
    if yabai ~= "" then
      vim.system({ yabai, "-m", "window", "--focus", direction }, { detach = true })
    end
  end
end

return M
