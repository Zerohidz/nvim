-- codediff.nvim: VSCode tarzı git diff. unified.nvim'in ve neo-tree git_status'un (<leader>ge) yerine.
--   * Varsayılan tek görünüm (inline): silinenler kırmızı, eklenenler yeşil. `t` ile yan yana görünüme geçilir.
--   * Değişen dosyalar paneli sağda (config/sidebar.lua). j/k ile gezince diff o dosyaya geçer.
--   * Panelde neo-tree tuşları: ga/gu stage/unstage, gr değişikliği geri al, gp/gl push/pull.
--     Plugin'in kendi tuşları: `-` stage/unstage, S/U tümünü stage/unstage, X geri al, g? yardım.

local sidebar_position = require("config.sidebar").position -- "left" | "right"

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

  local nav = {
    { "l", open, "Klasörü aç/kapa, dosyada diff'e geç" },
    { "h", close, "Klasörü kapat / üst klasöre çık" },
    { "z", function() set_all(false) end, "Tüm klasörleri kapat" },
    { "Z", function() set_all(true) end, "Tüm klasörleri aç" },
  }
  for _, m in ipairs(nav) do
    vim.keymap.set("n", m[1], m[2], { buffer = buf, nowait = true, desc = "CodeDiff: " .. m[3] })
  end
end

return {
  "esmuellert/codediff.nvim",
  cmd = "CodeDiff",
  keys = {
    { "<leader>ge", "<cmd>CodeDiff<cr>", desc = "Git değişiklikleri + diff (CodeDiff)" },
    { "<leader>gV", "<cmd>CodeDiff file HEAD<cr>", desc = "Diff: bu dosya (CodeDiff)" },
    { "<leader>gH", "<cmd>CodeDiff history %<cr>", desc = "Bu dosyanın git geçmişi (CodeDiff)" },
  },
  opts = {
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
      explorer = {
        restore = "X",
        -- gu/gs plugin'de grup gizleme; neo-tree'deki anlamlarıyla (gu = unstage) çakışmasın
        toggle_changes = false,
        toggle_staged = false,
      },
    },
  },
  config = function(_, opts)
    require("codediff").setup(opts)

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
