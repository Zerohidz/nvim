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
    },
  },
}
