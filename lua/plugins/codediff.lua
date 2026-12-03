-- codediff.nvim: VSCode tarzı git diff. unified.nvim'in ve neo-tree git_status'un (<leader>ge) yerine.
--   * `yoh` silinen bloğu kopyalar. `t` ile yan yana görünüme geçilir.
--   * Değişen dosyalar paneli sağda (config/sidebar.lua). j/k ile gezince diff o dosyaya geçer.
--   * Panelde neo-tree tuşları: ga/gu stage/unstage, gr değişikliği geri al, gp/gl push/pull.
--     Plugin'in kendi tuşları: `-` stage/unstage, S/U tümünü stage/unstage, X geri al, g? yardım.

local sidebar_position = require("config.sidebar").position -- "left" | "right"

local review_tab

local function is_working_diff(session)
  local panel = session and session.panel
  return panel
    and panel.name == "explorer"
    and not panel.data.source_revisions
    and not panel.data.base_revision
    and not panel.data.pathspec
end

local function is_review_diff(session)
  return session and not is_working_diff(session)
end

local function working_diff_tab(lifecycle, root)
  root = vim.uv.fs_realpath(root) or root
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local session = lifecycle.get_session(tab)
    if is_working_diff(session) and session.git_root
      and (vim.uv.fs_realpath(session.git_root) or session.git_root) == root
    then
      return tab
    end
  end
end

local function leave_diff_tab(tab)
  local tabs = vim.api.nvim_list_tabpages()
  local index = vim.api.nvim_tabpage_get_number(tab)
  local other = tabs[vim.fn.tabpagenr("#")] or tabs[index - 1] or tabs[index + 1]
  if other then
    vim.api.nvim_set_current_tabpage(other)
  else
    vim.cmd.tabnew()
  end
end

local function toggle_review_diff()
  local lifecycle = require("codediff.ui.lifecycle")
  local tab = vim.api.nvim_get_current_tabpage()
  if is_review_diff(lifecycle.get_session(tab)) then
    review_tab = tab
    leave_diff_tab(tab)
    return
  end

  if review_tab and vim.api.nvim_tabpage_is_valid(review_tab) and is_review_diff(lifecycle.get_session(review_tab)) then
    vim.api.nvim_set_current_tabpage(review_tab)
    return
  end
  for _, candidate in ipairs(vim.fn.reverse(vim.api.nvim_list_tabpages())) do
    if is_review_diff(lifecycle.get_session(candidate)) then
      vim.api.nvim_set_current_tabpage(candidate)
      return
    end
  end
  vim.notify("Açık bir CodeDiff incelemesi yok. Space g l ile bir commit aralığı seçebilirsin.")
end

local function toggle_working_diff()
  local lifecycle = require("codediff.ui.lifecycle")
  local tab = vim.api.nvim_get_current_tabpage()
  local session = lifecycle.get_session(tab)
  if is_working_diff(session) then
    leave_diff_tab(tab)
    return
  end

  local root = session and session.git_root
  if not root or root == "" then
    root = vim.fs.root(0, ".git") or vim.fs.root(vim.uv.cwd(), ".git")
  end
  if not root then
    vim.notify("Bu görünüm için bir Git çalışma ağacı bulunamadı.", vim.log.levels.WARN)
    return
  end
  local existing = working_diff_tab(lifecycle, root)
  if existing then
    vim.api.nvim_set_current_tabpage(existing)
    return
  end
  vim.cmd.CodeDiff({ "--repo", root })
end

local function apply_diff_palette()
  local light = vim.o.background == "light"
  vim.api.nvim_set_hl(0, "CodeDiffPaletteLineDelete", { bg = light and "#ffebe9" or "#3a252b" })
  vim.api.nvim_set_hl(0, "CodeDiffPaletteCharDelete", { bg = light and "#ffb8b4" or "#61363f" })
  vim.api.nvim_set_hl(0, "CodeDiffPaletteLineInsert", { bg = light and "#dafbe1" or "#233629" })
  vim.api.nvim_set_hl(0, "CodeDiffPaletteCharInsert", { bg = light and "#aceebb" or "#345943" })
end

local function corresponding_diff_row(changes, row, from, to)
  local offset = 0
  for _, change in ipairs(changes) do
    local source, target = change[from], change[to]
    if row < source.start_line then
      break
    end
    if row < source.end_line then
      return target.start_line + math.min(row - source.start_line, math.max(0, target.end_line - target.start_line - 1))
    end
    offset = target.end_line - source.end_line
  end
  return row + offset
end

local function yank_deleted_hunk(session, original_buf)
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local register = vim.v.register == '"' and "" or '"' .. vim.v.register
  if session.single_side == "original" then
    vim.cmd.normal({ args = { register .. "yy" }, bang = true })
    return
  end

  local buf = vim.api.nvim_get_current_buf()
  local last_row = vim.api.nvim_buf_line_count(buf)
  local diff = session.stored_diff_result
  for _, change in ipairs(diff and diff.changes or {}) do
    local old = change.original
    local range = buf == original_buf and old or change.modified
    -- An inline deletion past EOF is displayed above the final buffer line.
    local first = math.min(range.start_line, last_row)
    local last = math.max(first, range.end_line - 1)
    if row >= first and row <= last and old.end_line > old.start_line then
      vim.api.nvim_buf_call(original_buf, function()
        local view = vim.fn.winsaveview()
        vim.cmd.normal({
          args = { ("%dG%s%dyy"):format(old.start_line, register, old.end_line - old.start_line) },
          bang = true,
        })
        vim.fn.winrestview(view)
      end)
      return
    end
  end
  vim.notify("Bu konumda kopyalanacak silinmiş satır yok.")
end

local function open_code_diff_file(tab, path, lifecycle, from_file)
  local diff_win = vim.api.nvim_get_current_win()
  local cursor = from_file and vim.api.nvim_win_get_cursor(diff_win)
  local tabs = vim.api.nvim_list_tabpages()
  local editor = vim.t[tab].codediff_editor_tab
  if not editor or not vim.api.nvim_tabpage_is_valid(editor) or lifecycle.get_session(editor) then
    editor = tabs[vim.api.nvim_tabpage_get_number(tab) - 1]
  end
  if not editor or lifecycle.get_session(editor) then
    vim.cmd.tabnew()
    editor = vim.api.nvim_get_current_tabpage()
  end

  local win = vim.api.nvim_tabpage_get_win(editor)
  local ok, err = pcall(vim.api.nvim_win_set_buf, win, vim.fn.bufadd(path))
  if not ok then
    vim.notify(tostring(err), vim.log.levels.WARN)
    return false
  end
  vim.api.nvim_set_current_win(win)
  if cursor then
    pcall(vim.api.nvim_win_set_cursor, win, cursor)
  end
  vim.t[tab].codediff_editor_tab = editor
  vim.t[editor].codediff_return = { tab = tab, win = diff_win }
  return true
end

local function goto_working_definition(tab, path, lifecycle)
  local symbol = vim.fn.expand("<cword>")
  if symbol == "" or vim.fn.filereadable(path) ~= 1 then
    vim.notify("Güncel dosyada tanımı aranabilecek bir sembol bulunamadı.", vim.log.levels.WARN)
    return
  end

  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local snapshot = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  if not open_code_diff_file(tab, path, lifecycle, true) then
    return
  end
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  local current = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local diff = require("codediff.core.diff").compute_diff(snapshot, current)
  if diff then
    local target = corresponding_diff_row(diff.changes, row, "original", "modified")
    local line = current[target]
    if line == snapshot[row] then
      row = target
    elseif line then
      local pattern = [[\<\V]] .. vim.fn.escape(symbol, [[\]]) .. [[\>]]
      local _, start, finish = unpack(vim.fn.matchstrpos(line, pattern))
      if start >= 0 and vim.fn.match(line, pattern, finish) < 0 then
        row, col = target, start
      else
        line = nil
      end
    end
    if not line then
      vim.notify("Sembolün güncel dosyadaki konumu bulunamadı.", vim.log.levels.WARN)
      return
    end
  else
    return
  end

  local cursor = { row, col }
  vim.api.nvim_win_set_cursor(win, cursor)
  if #vim.lsp.get_clients({ bufnr = buf, method = "textDocument/definition" }) > 0 then
    vim.lsp.buf.definition()
    return
  end

  vim.notify("Güncel dosya açıldı. LSP hazır olunca tanım aranacak.")
  local autocmd = vim.api.nvim_create_autocmd("LspAttach", {
    buffer = buf,
    callback = function(event)
      local client = vim.lsp.get_client_by_id(event.data.client_id)
      if client and client:supports_method("textDocument/definition", buf) then
        vim.schedule(function()
          if vim.api.nvim_get_current_win() == win and vim.api.nvim_get_current_buf() == buf
            and vim.deep_equal(vim.api.nvim_win_get_cursor(win), cursor)
          then
            vim.lsp.buf.definition()
          end
        end)
        return true
      end
    end,
  })
  vim.defer_fn(function()
    pcall(vim.api.nvim_del_autocmd, autocmd)
  end, 30000)
end

local function setup_diff_navigation()
  local buffer_path = require("config.buffer_path")
  local lifecycle = require("codediff.ui.lifecycle")
  local keymaps = require("codediff.ui.view.keymaps")
  local toggle = require("codediff.ui.view.toggle")
  local panes = require("codediff.ui.view.actions.panes")
  local view = require("codediff.ui.view")
  local setup_all_keymaps = keymaps.setup_all_keymaps
  local toggle_layout = toggle.toggle
  local create_view = view.create
  local pending_cursors = setmetatable({}, { __mode = "k" })

  -- Multiple asynchronous status requests can finish after the first one opens a tab.
  view.create = function(config, filetype, on_ready)
    if not on_ready and not config.exit_on_close and is_working_diff(config) and config.git_root then
      local existing = working_diff_tab(lifecycle, config.git_root)
      if existing then
        vim.api.nvim_set_current_tabpage(existing)
        return
      end
    end
    return create_view(config, filetype, on_ready)
  end

  vim.api.nvim_create_autocmd("BufUnload", {
    group = vim.api.nvim_create_augroup("codediff_unloaded_pane", { clear = true }),
    callback = function(event)
      for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
        local session = lifecycle.get_session(tab)
        local refresh = session and session.refresh
        if session and session.panel and session.panel.data.current_selection and not session.merge
          and (not refresh or not refresh.loading)
          and (session.modified_bufnr == event.buf or session.original_bufnr == event.buf)
        then
          local generation = refresh and refresh.generation
          vim.schedule(function()
            if lifecycle.get_session(tab) ~= session
              or (session.modified_bufnr ~= event.buf and session.original_bufnr ~= event.buf)
              or vim.api.nvim_buf_is_loaded(event.buf)
              or (session.refresh and session.refresh.generation ~= generation)
            then
              return
            end
            if session.single_side == "original" and not session.modified_win and session.original_win
              and vim.api.nvim_win_is_valid(session.original_win)
            then
              session.modified_win = session.original_win
            end
            require("codediff.ui.refresh").select(tab, nil)
          end)
        end
      end
    end,
  })

  vim.api.nvim_create_autocmd("TabLeave", {
    group = vim.api.nvim_create_augroup("codediff_last_review", { clear = true }),
    callback = function()
      local tab = vim.api.nvim_get_current_tabpage()
      if is_review_diff(lifecycle.get_session(tab)) then
        review_tab = tab
      end
    end,
  })

  vim.keymap.set("n", "<leader>gn", function()
    local tab = vim.api.nvim_get_current_tabpage()
    local session = lifecycle.get_session(tab)
    if not session or not session.panel then
      return
    end
    if session.panel.name == "history" then
      require("codediff.ui.history").toggle_visibility(lifecycle.get_panel_view(tab))
    else
      panes.toggle_explorer({ tabpage = tab })
    end
  end, { desc = "CodeDiff: Yan paneli aç / gizle" })

  vim.keymap.set("n", "gd", function()
    local tab = vim.api.nvim_get_current_tabpage()
    local buf = vim.api.nvim_get_current_buf()
    local session = lifecycle.get_session(tab)
    if session then
      local ref, side = buffer_path.diff_file(session, buf)
      local virtual = side == "original" and lifecycle.is_original_virtual(tab)
        or side == "modified" and lifecycle.is_modified_virtual(tab)
      if virtual and ref and ref.absolute and ref.absolute ~= "" then
        goto_working_definition(tab, ref.absolute, lifecycle)
        return
      end
    end
    vim.cmd.normal({ args = { "gd" }, bang = true })
  end, { desc = "Yerel tanıma git / CodeDiff dosyasını çözümle" })

  vim.keymap.set("n", "go", function()
    if vim.v.count > 0 then
      vim.cmd.normal({ args = { vim.v.count .. "go" }, bang = true })
      return
    end
    local tab = vim.api.nvim_get_current_tabpage()
    local buf = vim.api.nvim_get_current_buf()
    local session = lifecycle.get_session(tab)
    if session then
      local panel = lifecycle.get_panel_view(tab)
      local path
      if panel and buf == panel.bufnr then
        local node = panel.tree and panel.tree:get_node()
        local data = node and node.data
        if data and data.path and data.type ~= "group" and data.type ~= "directory" then
          local root = data.git_root or panel.git_root or session.git_root
          path = root and vim.fs.joinpath(root, data.path)
        end
      else
        local ref = buffer_path.diff_file(session, buf)
        path = ref and ref.absolute
      end
      if not path or vim.fn.filereadable(path) ~= 1 then
        vim.notify("Çalışma ağacında açılabilecek bir dosya bulunamadı.", vim.log.levels.WARN)
        return
      end
      open_code_diff_file(tab, path, lifecycle, not (panel and buf == panel.bufnr))
      return
    end

    local target = vim.t.codediff_return
    if target and vim.api.nvim_tabpage_is_valid(target.tab) and lifecycle.get_session(target.tab) then
      vim.api.nvim_set_current_tabpage(target.tab)
      if vim.api.nvim_win_is_valid(target.win) then
        vim.api.nvim_set_current_win(target.win)
      end
      return
    end
    vim.cmd.normal({ args = { "go" }, bang = true })
  end, { desc = "CodeDiff'e dön / dosyada bayta git" })

  toggle.toggle = function(tabpage)
    tabpage = tabpage or vim.api.nvim_get_current_tabpage()
    local session = lifecycle.get_session(tabpage)
    local win = vim.api.nvim_get_current_win()
    local position
    if session and (win == session.original_win or win == session.modified_win) then
      local cursor = vim.api.nvim_win_get_cursor(win)
      local original = session.single_side == "original"
        or (session.layout ~= "inline" and win == session.original_win)
      local diff = session.stored_diff_result
      local changes = diff and diff.changes or {}
      position = {
        original = original and cursor[1] or corresponding_diff_row(changes, cursor[1], "modified", "original"),
        modified = original and corresponding_diff_row(changes, cursor[1], "original", "modified") or cursor[1],
        col = cursor[2],
        paths = { session.original, session.modified },
      }
    end
    local toggled = toggle_layout(tabpage)
    if session and position and toggled then
      position.layout = session.layout
      pending_cursors[session] = position
    end
    return toggled
  end

  keymaps.setup_all_keymaps = function(tabpage, original_buf, modified_buf, ...)
    setup_all_keymaps(tabpage, original_buf, modified_buf, ...)
    local session = lifecycle.get_session(tabpage)
    if not session then
      return
    end

    lifecycle.begin_keymap_scope(tabpage, "deleted_hunk_yank")
    if not session.merge and session.single_side ~= "modified" and vim.api.nvim_buf_is_loaded(original_buf) then
      local function yank()
        yank_deleted_hunk(session, original_buf)
      end
      local opts = { desc = "CodeDiff: Silinmiş satırları kopyala" }
      if session.layout ~= "inline" or session.single_side == "original" then
        lifecycle.set_buf_keymap(tabpage, original_buf, "n", "yoh", yank, opts)
      end
      if not session.single_side then
        lifecycle.set_buf_keymap(tabpage, modified_buf, "n", "yoh", yank, opts)
      end
    end
    lifecycle.end_keymap_scope(tabpage, "deleted_hunk_yank")

    local position = pending_cursors[session]
    if position then
      pending_cursors[session] = nil
      local generation = session.refresh and session.refresh.generation
      vim.schedule(function()
        local refresh = session.refresh
        if lifecycle.get_session(tabpage) ~= session
          or (refresh and refresh.generation ~= generation)
          or session.layout ~= position.layout
          or not vim.deep_equal({ session.original, session.modified }, position.paths)
        then
          return
        end

        local function restore(win, row)
          if win and vim.api.nvim_win_is_valid(win) then
            local buf = vim.api.nvim_win_get_buf(win)
            row = math.max(1, math.min(row, vim.api.nvim_buf_line_count(buf)))
            local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
            vim.api.nvim_win_set_cursor(win, { row, math.min(position.col, #line) })
          end
        end
        if session.layout == "inline" then
          restore(session.modified_win, session.single_side == "original" and position.original or position.modified)
        else
          restore(session.original_win, position.original)
          restore(session.modified_win, position.modified)
        end
      end)
    end
  end
end

-- Panelde neo-tree git_status tuşları. ga/gu ikisi de plugin'in stage/unstage geçişini (`-`)
-- çağırır: imleç "Changes" altındaysa stage eder, "Staged Changes" altındaysa unstage eder.
local function neotree_keys(buf)
  local function git(args, ok_msg)
    local root = vim.fs.root(0, ".git") or vim.uv.cwd()
    vim.notify("git " .. table.concat(args, " ") .. " …")
    vim.system(vim.list_extend({ "git" }, args), { cwd = root, text = true }, function(res)
      vim.schedule(function()
        if res.code == 0 then
          vim.notify(ok_msg)
        else
          vim.notify(vim.trim((res.stderr ~= "" and res.stderr) or res.stdout), vim.log.levels.ERROR)
        end
      end)
    end)
  end
  local maps = {
    { "ga", "-", "Stage et (git add)", true },
    { "gu", "-", "Unstage et", true },
    { "gr", "X", "Değişiklikleri geri al", true },
    { "gp", function() git({ "push" }, "Push tamam") end, "git push" },
    { "gl", function() git({ "pull" }, "Pull tamam") end, "git pull" },
  }
  for _, m in ipairs(maps) do
    vim.keymap.set("n", m[1], m[2], { buffer = buf, remap = m[4] or false, nowait = true, desc = "CodeDiff: " .. m[3] })
  end

  -- Neo-tree gibi gezinme: l aç/kapa (dosyada diff'e geç), h kapat/üst klasöre çık, z hepsini kapat, Z hepsini aç.
  local function explorer()
    local view = require("codediff.ui.lifecycle").get_panel_view(vim.api.nvim_get_current_tabpage())
    return view and view.tree and view or nil
  end
  local function each_node(tree, fn)
    local function walk(node)
      fn(node)
      for _, id in ipairs(node:get_child_ids()) do
        walk(tree:get_node(id))
      end
    end
    for _, node in ipairs(tree:get_nodes()) do
      walk(node)
    end
  end
  local function goto_node(node)
    if node and node._line then
      pcall(vim.api.nvim_win_set_cursor, 0, { node._line, 0 })
    end
  end

  local function open()
    local ex = explorer()
    local node = ex and ex.tree:get_node()
    if not node then
      return
    end
    if node:is_foldable() then
      if node:is_expanded() then node:collapse() else node:expand() end
      ex.tree:render()
      goto_node(node)
    elseif node.data then
      ex.on_file_select(node.data)
      vim.schedule(function()
        local _, mod_win = require("codediff.ui.lifecycle").get_windows(ex.tabpage)
        if mod_win and vim.api.nvim_win_is_valid(mod_win) then
          vim.api.nvim_set_current_win(mod_win)
        end
      end)
    end
  end

  local function close()
    local ex = explorer()
    local node = ex and ex.tree:get_node()
    if not node then
      return
    end
    if not (node:is_foldable() and node:is_expanded()) then
      node = node._parent_id and ex.tree:get_node(node._parent_id)
      if not node then
        return
      end
    end
    node:collapse()
    ex.tree:render()
    goto_node(node)
  end

  local function set_all(expanded)
    local ex = explorer()
    if not ex then
      return
    end
    local current = ex.tree:get_node()
    each_node(ex.tree, function(node)
      -- Gruplar (Changes / Staged Changes) açık kalır, sadece klasörler kapanır/açılır
      if node.data and node.data.type == "directory" then
        if expanded then node:expand() else node:collapse() end
      end
    end)
    ex.tree:render()
    -- imleç kapanan bir klasörün içinde kaldıysa en yakın görünen üst düğüme git
    while current and not current._line and current._parent_id do
      current = ex.tree:get_node(current._parent_id)
    end
    goto_node(current)
  end

  local previous_width
  local function toggle_width()
    local ex = explorer()
    local win = ex and ex.split.winid
    if not win or not vim.api.nvim_win_is_valid(win) then
      return
    end

    if previous_width then
      vim.api.nvim_win_set_width(win, previous_width)
      previous_width = nil
      ex.tree:render()
      return
    end

    local width = vim.api.nvim_win_get_width(win)
    local limit = math.max(width, vim.o.columns - vim.o.winminwidth - 1)
    local prepare_node = require("codediff.ui.explorer.nodes").prepare_node
    local function row_text(node, columns)
      -- Sağdaki Git durumuna kadar eklenen hizalama boşluklarını ölçümden çıkar.
      return (prepare_node(node, columns):content():gsub(" +", " "))
    end

    local needed = width
    for row = 1, vim.api.nvim_buf_line_count(buf) do
      local node = ex.tree:get_node(row)
      if node and needed < limit then
        local full = row_text(node, limit)
        if row_text(node, needed) ~= full then
          local low, high = needed + 1, limit
          while low < high do
            local mid = math.floor((low + high) / 2)
            if row_text(node, mid) == full then
              high = mid
            else
              low = mid + 1
            end
          end
          needed = low
        end
      end
    end

    if needed > width then
      vim.api.nvim_win_set_width(win, needed)
      if vim.api.nvim_win_get_width(win) > width then
        previous_width = width
        ex.tree:render()
      end
    end
  end

  local nav = {
    { "l", open, "Klasörü aç/kapa, dosyada diff'e geç" },
    { "h", close, "Klasörü kapat / üst klasöre çık" },
    { "z", function() set_all(false) end, "Tüm klasörleri kapat" },
    { "Z", function() set_all(true) end, "Tüm klasörleri aç" },
    { "e", toggle_width, "Paneli dosya adlarına göre genişlet / geri al" },
  }
  for _, m in ipairs(nav) do
    vim.keymap.set("n", m[1], m[2], { buffer = buf, nowait = true, desc = "CodeDiff: " .. m[3] })
  end
end

return {
  "esmuellert/codediff.nvim",
  cmd = "CodeDiff",
  keys = {
    { "<leader>ge", toggle_review_diff, desc = "CodeDiff incelemesini aç / gizle" },
    { "<leader>gw", toggle_working_diff, desc = "Çalışma ağacı diff’ini aç / gizle" },
    { "<leader>gV", "<cmd>CodeDiff file HEAD<cr>", desc = "Diff: bu dosya (CodeDiff)" },
  },
  opts = {
    highlights = {
      line_delete = "CodeDiffPaletteLineDelete",
      char_delete = "CodeDiffPaletteCharDelete",
      line_insert = "CodeDiffPaletteLineInsert",
      char_insert = "CodeDiffPaletteCharInsert",
    },
    diff = {
      layout = "inline",
    },
    explorer = {
      -- "right" plugin'in ayar listesinde yok; panel bileşeni destekliyor, yerleşimi aşağıda yamalıyoruz.
      position = sidebar_position,
      view_mode = "tree",
      auto_open_on_cursor = true, -- j/k ile gezerken diff o dosyaya geçsin
    },
    keymaps = {
      view = {
        toggle_explorer = false, -- <leader>b, LazyVim'in buffer kısayollarına açık kalsın.
      },
      explorer = {
        restore = "X",
        -- gu/gs plugin'de grup gizleme; neo-tree'deki anlamlarıyla (gu = unstage) çakışmasın
        toggle_changes = false,
        toggle_staged = false,
      },
    },
  },
  config = function(_, opts)
    apply_diff_palette()
    setup_diff_navigation()
    require("codediff").setup(opts)
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("codediff_palette", { clear = true }),
      callback = function()
        apply_diff_palette()
        require("codediff.ui.highlights").setup()
      end,
    })

    -- layout.arrange "left değilse alt panel" varsayıyor ve sağdaki paneli yüksekliğe göre
    -- boyutluyor. Sağ panelde hesap sırasında "left" gibi davranmasını sağla (sadece genişlik ayarlar).
    if sidebar_position == "right" then
      local config = require("codediff.config")
      local layout = require("codediff.ui.layout")
      local arrange = layout.arrange
      layout.arrange = function(...)
        local explorer = config.options.explorer
        explorer.position = "left"
        local ok, err = pcall(arrange, ...)
        explorer.position = "right"
        if not ok then
          error(err, 0)
        end
      end
    end

    vim.api.nvim_create_autocmd("FileType", {
      group = vim.api.nvim_create_augroup("codediff_neotree_keys", { clear = true }),
      pattern = "codediff-explorer",
      callback = function(ev) neotree_keys(ev.buf) end,
    })
  end,
}
