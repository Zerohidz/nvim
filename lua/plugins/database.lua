-- Database browsing and schema-aware SQL completion inside Neovim.
local sql_ft = { "sql", "mysql", "plsql" }
local function is_sql()
  return vim.tbl_contains(sql_ft, vim.bo.filetype)
end

return {
  { "tpope/vim-dadbod", cmd = "DB" },
  {
    "joryeugene/dadbod-grip.nvim",
    opts = {},
    config = function(_, opts)
      -- Grip has no storage option. Keep per-project state outside ~/dev.
      local paths = require("dadbod-grip.paths")
      local grip_dir = paths.grip_dir
      local dev_prefix = (vim.uv.fs_realpath(vim.fn.expand("~/dev")) or vim.fn.expand("~/dev")) .. "/"
      paths.grip_dir = function()
        local cwd = vim.uv.fs_realpath(vim.fn.getcwd()) or vim.fn.getcwd()
        if not vim.startswith(cwd, dev_prefix) then return grip_dir() end
        local root = vim.fs.root(cwd, ".git") or paths.project_root()
        return vim.fn.stdpath("state") .. "/grip/projects/" .. vim.fn.sha256(root)
      end
      require("dadbod-grip").setup(opts)
      require("config.database_grip").setup()
      local connections = require("dadbod-grip.connections")
      local list = connections.list
      connections.list = function()
        local result = list()
        local seen = {}
        for _, connection in ipairs(result) do seen[connection.url] = true end
        -- Eski DBUI bağlantılarını yerinde oku; kayıtlı dosyalara dokunma.
        local path = (vim.g.db_ui_save_location or vim.fn.stdpath("data") .. "/dadbod_ui") .. "/connections.json"
        if vim.fn.filereadable(path) == 0 then return result end
        local ok, saved = pcall(vim.fn.json_decode, table.concat(vim.fn.readfile(path), "\n"))
        if not ok or type(saved) ~= "table" then return result end
        for _, connection in ipairs(saved) do
          if type(connection) == "table" and type(connection.name) == "string"
            and type(connection.url) == "string" and not seen[connection.url] then
            result[#result + 1] = { name = connection.name, url = connection.url, source = "dbui" }
            seen[connection.url] = true
          end
        end
        return result
      end
    end,
    keys = {
      { "<leader>vg", "<cmd>GripConnect<cr>", desc = "Veritabanı bağlantısını seç" },
      { "<leader>va", "<cmd>GripConnect<cr>", desc = "Veritabanı bağlantılarını yönet" },
      { "<leader>vv", function() require("config.database_grip").toggle_workspace() end,
        desc = "Grip ve editör arasında geçiş" },
      { "<leader>vt", function() require("config.database_grip").toggle_workspace() end,
        desc = "Grip ve editör arasında geçiş" },
    },
  },
  {
    "kristijanhusak/vim-dadbod-completion",
    dependencies = { "tpope/vim-dadbod" },
    ft = sql_ft,
    init = function()
      vim.g.omni_sql_default_compl_type = "syntax"
      vim.g.loaded_sql_completion = true
    end,
  },
  {
    "saghen/blink.cmp",
    dependencies = { "kristijanhusak/vim-dadbod-completion" },
    opts = function(_, opts)
      opts.sources.providers.dadbod = {
        name = "Dadbod",
        module = "vim_dadbod_completion.blink",
      }
      opts.sources.per_filetype = opts.sources.per_filetype or {}
      for _, ft in ipairs(sql_ft) do
        opts.sources.per_filetype[ft] = { "dadbod", "snippets", "buffer" }
      end

      -- Keep LazyVim's snippet/AI Tab behavior outside SQL buffers.
      opts.keymap["<Tab>"] = {
        function(cmp)
          if not is_sql() then return end
          local col = vim.api.nvim_win_get_cursor(0)[2]
          local before = vim.api.nvim_get_current_line():sub(1, col)
          if not cmp.is_visible() and before:match("^%s*$") then return end
          return cmp.select_next() or cmp.show()
        end,
        LazyVim.cmp.map({ "snippet_forward", "ai_nes", "ai_accept" }),
        "fallback",
      }
      opts.keymap["<S-Tab>"] = {
        function(cmp)
          if is_sql() then return cmp.select_prev() end
        end,
        "snippet_backward",
        "fallback",
      }
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "sql" } },
  },
}
