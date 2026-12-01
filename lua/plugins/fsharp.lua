-- F# desteği: treesitter highlight + fsautocomplete LSP + fantomas formatter.
-- LazyVim'in lang.dotnet extra'sı omnisharp'ı da açtığı için (roslyn ile çakışır)
-- onun yerine sadece F# parçaları burada.
return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "fsharp" } },
  },
  {
    "mason-org/mason.nvim",
    opts = { ensure_installed = { "fsautocomplete", "fantomas" } },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        fsautocomplete = {},
      },
    },
  },
  {
    "stevearc/conform.nvim",
    optional = true,
    opts = {
      formatters_by_ft = {
        fsharp = { "fantomas" },
      },
    },
  },
}
