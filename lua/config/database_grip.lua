local M = {}

function M.setup()
  local view = require("dadbod-grip.view")
  local data = require("dadbod-grip.data")
  local setup_keymaps = view._setup_keymaps
  view._setup_keymaps = function(buf)
    setup_keymaps(buf)
    local original = vim.api.nvim_buf_call(buf, function()
      return vim.fn.maparg("K", "n", false, true).callback
    end)
    if type(original) ~= "function" then return end
    vim.keymap.set("n", "K", function()
      local session = view._sessions[buf]
      local cell = view.get_cell(buf)
      local grid_win = vim.api.nvim_get_current_win()
      if not session or not cell then return original() end
      original()
      local popup_win = vim.api.nvim_get_current_win()
      if popup_win == grid_win then return end
      local popup_buf = vim.api.nvim_get_current_buf()
      local columns = session.state.columns
      local max_width = 0
      for _, col in ipairs(columns) do max_width = math.max(max_width, vim.fn.strdisplaywidth(col)) end
      local function edit()
        if view._sessions[buf] ~= session or not vim.api.nvim_win_is_valid(grid_win) then return end
        if not view._is_editable(session) then
          vim.notify("Read-only: no primary key detected", vim.log.levels.INFO)
          return
        end
        local line = vim.api.nvim_win_get_cursor(popup_win)[1]
        local lines = vim.api.nvim_buf_get_lines(popup_buf, 0, line, false)
        local selected
        for i = #lines, 1, -1 do
          for _, col in ipairs(columns) do
            local prefix = " " .. col .. string.rep(" ", max_width - vim.fn.strdisplaywidth(col)) .. "   "
            if lines[i]:sub(1, #prefix) == prefix then selected = col; break end
          end
          if selected then break end
        end
        if not selected then return end
        local render = session._render
        for index, row in ipairs(render.ordered) do
          local pos = render.byte_positions[index] and render.byte_positions[index][selected]
          if row == cell.row_idx and pos then
            vim.api.nvim_win_set_cursor(grid_win, { render.data_start + index - 1, pos.start })
            break
          end
        end
        vim.api.nvim_create_autocmd("BufEnter", {
          buffer = popup_buf, once = true,
          callback = function()
            vim.schedule(function()
              if not vim.api.nvim_buf_is_valid(popup_buf) or not vim.api.nvim_win_is_valid(popup_win) then return end
              local updated = {}
              for _, col in ipairs(columns) do
                local value = data.effective_value(session.state, cell.row_idx, col)
                local prefix = " " .. col .. string.rep(" ", max_width - vim.fn.strdisplaywidth(col)) .. "   "
                local ok, decoded = pcall(vim.fn.json_decode, value or "")
                local json = ok and type(decoded) == "table" and view._json_to_lines(decoded) or nil
                if json and #json > 0 then
                  updated[#updated + 1] = prefix .. json[1]
                  for i = 2, #json do updated[#updated + 1] = string.rep(" ", #prefix) .. json[i] end
                else
                  updated[#updated + 1] = prefix .. (value and value:gsub("\n", "↵"):gsub("\r", "") or "NULL")
                end
              end
              local cursor = vim.api.nvim_win_get_cursor(popup_win)
              vim.bo[popup_buf].modifiable = true
              vim.api.nvim_buf_set_lines(popup_buf, 0, -1, false, updated)
              vim.bo[popup_buf].modifiable = false
              vim.api.nvim_win_set_cursor(popup_win, { math.min(cursor[1], #updated), 0 })
            end)
          end,
        })
        session.on_edit(buf, {
          row_idx = cell.row_idx, col_name = selected,
          value = data.effective_value(session.state, cell.row_idx, selected),
          storage_type = data.cell_type(session.state, cell.row_idx, selected),
        })
      end
      for _, key in ipairs({ "i", "<CR>" }) do
        vim.keymap.set("n", key, edit, { buffer = popup_buf, silent = true, desc = "Edit row field" })
      end
    end, { buffer = buf, silent = true, desc = "Row view" })
  end
end

return M
