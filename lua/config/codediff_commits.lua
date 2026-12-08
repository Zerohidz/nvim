local M = {}

function M.open(file_only)
  local file = vim.api.nvim_buf_get_name(0)
  if vim.bo.buftype ~= "" or file == "" then
    file = nil
  end
  if file_only and not file then
    vim.notify("Önce bir Git dosyası aç.", vim.log.levels.WARN)
    return
  end

  local cwd = file and vim.fs.dirname(file) or vim.uv.cwd()
  local root = Snacks.git.get_root(cwd)
  if not root then
    vim.notify("Git deposu bulunamadı.", vim.log.levels.WARN)
    return
  end
  local relative_file = file_only and vim.fs.relpath(root, file) or nil

  local function git(args, stdin)
    return vim.system(vim.list_extend({ "git" }, args), { cwd = root, text = true, stdin = stdin }):wait()
  end

  local pick = file_only and Snacks.picker.git_log_file or Snacks.picker.git_log
  return pick({
    cwd = root,
    follow = false,
    focus = "input",
    title = file_only and "Dosya commit’leri · Space g H" or "Repo commit’leri · Space g l",
    win = {
      input = {
        keys = { ["<Space>"] = "select_and_next" },
        footer = {
          { " ↑↓ ", "Special" },
          { " Yaz ", "Special" },
          { "Ara  ", "FloatFooter" },
          { "Tab ", "Special" },
          { "İşaretle  ", "FloatFooter" },
          { "Enter ", "Special" },
          { "Diff", "FloatFooter" },
        },
        footer_pos = "left",
      },
      list = {
        keys = { ["<Space>"] = "select_and_next" },
      },
    },
    confirm = function(picker)
      local selected = picker:selected({ fallback = true })
      if #selected == 0 then
        return
      end
      if #selected > 2 then
        vim.notify("Bir commit veya aralığın iki ucunu seç.", vim.log.levels.WARN)
        return
      end

      local oldest = selected[1].commit
      local newest = selected[2] and selected[2].commit or oldest
      if oldest ~= newest and git({ "merge-base", "--is-ancestor", oldest, newest }).code ~= 0 then
        if git({ "merge-base", "--is-ancestor", newest, oldest }).code ~= 0 then
          vim.notify("Aynı geçmiş üzerinde bir başlangıç ve bitiş commit’i seç.", vim.log.levels.WARN)
          return
        end
        oldest, newest = newest, oldest
      end

      local parent = git({ "rev-parse", "--verify", oldest .. "^" })
      if parent.code ~= 0 then
        local parents = git({ "cat-file", "-p", oldest })
        local headers = (parents.stdout or ""):match("^(.-)\n\n") or ""
        if parents.code ~= 0 or headers:find("\nparent ") then
          vim.notify("Başlangıç commit’inin ebeveyni okunamadı.", vim.log.levels.WARN)
          return
        end
        parent = git({ "hash-object", "-t", "tree", "--stdin" }, "")
      end
      if parent.code ~= 0 then
        vim.notify("Diff başlangıcı bulunamadı.", vim.log.levels.WARN)
        return
      end

      local args = { "--repo", root, vim.trim(parent.stdout), newest }
      if relative_file then
        vim.list_extend(args, { "--", ":(literal)" .. relative_file })
      end
      picker:close()
      vim.cmd.CodeDiff(args)
    end,
  })
end

return M
