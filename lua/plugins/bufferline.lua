return {
  "akinsho/bufferline.nvim",
  opts = {
    options = {
      always_show_bufferline = true,
      get_element_icon = function(buffer)
        if buffer.path == "" then return "", "" end
        return LazyVim.config.icons.ft[buffer.filetype]
      end,
      name_formatter = function(buffer)
        if buffer.path == "" then return "" end
        return buffer.name
      end,
      custom_areas = {
        left = function()
          local lifecycle = package.loaded["codediff.ui.lifecycle"]
          local session = lifecycle and lifecycle.get_session(vim.api.nvim_get_current_tabpage())
          if not session then return end
          local selection = session.panel and session.panel.data.current_selection
          local path = selection and selection.path or (session.modified and session.modified.absolute)
          if not path or path == "" then return end
          local name = vim.fn.fnamemodify(path, ":t"):gsub("%%", "%%%%")
          return { { text = " " .. name .. " (diff) ", link = "BufferLineBufferSelected" } }
        end,
      },
    },
  },
}
