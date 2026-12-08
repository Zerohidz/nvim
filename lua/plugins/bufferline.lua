return {
  "akinsho/bufferline.nvim",
  opts = {
    options = {
      always_show_bufferline = true,
      name_formatter = function(buffer)
        if buffer.path == "" then return "" end
        return buffer.name
      end,
    },
  },
}
