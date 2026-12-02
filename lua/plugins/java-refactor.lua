return {
  {
    "mfussenegger/nvim-jdtls",
    opts = function(_, opts)
      local project_name = opts.project_name
      opts.project_name = function(root_dir)
        local name = project_name(root_dir)
        if not name or vim.fn.filereadable(vim.fs.joinpath(root_dir, ".git")) ~= 1 then
          return name
        end
        -- Worktrees with the same directory name must not share Eclipse workspace state.
        local path = vim.uv.fs_realpath(root_dir) or root_dir
        return project_name(path) .. "-" .. vim.fn.sha256(path):sub(1, 12)
      end

      -- A dedicated JDTLS runtime leaves the project's JAVA_HOME alone.
      local java_home = vim.env.JDTLS_JAVA_HOME
      if not java_home and vim.fn.has("mac") == 1 then
        local prefix = vim.env.HOMEBREW_PREFIX or (vim.uv.os_uname().machine == "arm64" and "/opt/homebrew" or "/usr/local")
        java_home = prefix .. "/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"
      end
      local java = java_home and (java_home .. "/bin/java")
      if java and vim.fn.executable(java) == 1 then
        vim.list_extend(opts.cmd, { "--java-executable", java })
      end
      local configuration = opts.settings.java.configuration or {}
      opts.settings.java.configuration = configuration
      configuration.updateBuildConfiguration = "automatic"
      local java26 = vim.fn.expand("~/.jenv/versions/26")
      if vim.fn.getcwd() == vim.fn.expand("~/dev/JavaPlayground") and vim.fn.executable(java26 .. "/bin/java") == 1 then
        configuration.runtimes = {
          { name = "JavaSE-26", path = java26, default = true },
        }
      end
    end,
    init = function()
      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("JavaIntroduceParameter", { clear = true }),
        callback = function(args)
          local client = vim.lsp.get_client_by_id(args.data.client_id)
          if not client or client.name ~= "jdtls" then
            return
          end
          vim.keymap.set("x", "<leader>cxp", function()
            vim.lsp.buf.code_action({
              filter = function(action)
                return action.kind == "refactor.introduce.parameter"
              end,
              apply = true,
            })
          end, { buffer = args.buf, desc = "Introduce Parameter" })
        end,
      })
    end,
  },
}
