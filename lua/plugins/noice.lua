-- Mesajlar (bildirim, hata, uyarı, echo, LSP) sağdaki panellerin (neo-tree, DBUI,
-- dap-ui...) üstünü kapatmasın.
--
-- noice'nin varsayılan "notify" görünümü snacks.notifier backend'ini kullanıyor;
-- snacks her zaman sağ üstte (col = columns - width) açıldığı için sağ sidebar'ı
-- örtüyor. Bu dosya tüm mesaj tiplerini sol alttaki TEK mini görünüme bağlıyor:
-- noice aynı görünümdeki mesajları üst üste yığar, ayrı pencereler birbirini örtmez.
--   * bildirim / echo / LSP mesajı / LSP progress ("jdtls building...") -> notify_mini
--   * error / warning                                                  -> notify_mini
-- Süre tek yerden: views.notify_mini.timeout.
-- Kaçan mesaj kaybolmaz: <leader>n / <leader>snh / :Noice history
-- (<leader>n önce ekrandakileri kapatır, sonra geçmişi açar).
return {
  "folke/noice.nvim",
  config = function(_, opts)
    require("noice").setup(opts)

    -- LazyVim'in <leader>n'i snacks bildirim picker'ını açıyor; bildirimler artık
    -- snacks'e uğramadığı için onu noice geçmişine bağlıyoruz. Önce ekranda duran
    -- mini mesajları kapatıyoruz ki geçmiş penceresinin üstüne binmesinler.
    vim.keymap.set("n", "<leader>n", function()
      require("noice").cmd("dismiss")
      require("noice").cmd("history")
    end, { desc = "Bildirim/mesaj geçmişi (Noice)" })

    -- Terminalde winblend'i geri aç.
    -- noice, Normal arka planı boş görünce (plugin/after/transparency.lua yüzünden
    -- terminalde öyle) tüm popup'larda winblend'i 0'a çekiyor (noice/util/nui.lua).
    -- Neovide'da transparency.lua hiç çalışmadığı için orada zaten şeffaf.
    -- Sadece winblend'i olan görünümler (mini tabanlı olanlar) etkilenir.
    local function keep_winblend()
      pcall(function()
        require("noice.util.nui").transparent = false
      end)
    end
    keep_winblend()
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("NoiceKeepWinblend", { clear = true }),
      callback = function()
        -- noice'in kendi check_bg'si senkron çalışıp true'ya çekiyor; sonra düzelt.
        vim.schedule(keep_winblend)
      end,
    })
  end,
  opts = function(_, opts)
    opts.views = opts.views or {}

    -- Sol alt köşe; sağdaki sidebar'a hiç dokunmaz (col = 0 -> sol kenar).
    -- Tek görünüm olması önemli: alert/progress için ayrı görünüm tanımlarsak aynı
    -- köşede iki ayrı float açılıp birbirini örter.
    opts.views.notify_mini = {
      view = "mini", -- mini'nin boyut/kenarlık/winhighlight varsayılanlarını miras al
      backend = "mini",
      position = { row = -1, col = 0 },
      align = "message-left",
      win_options = { winblend = 30 },
      timeout = 4000, -- tüm mesaj tipleri için tek süre ayarı
    }

    -- noice'un kendi "mini" kullanımları da sağ altta açılmasın (bugün için
    -- notify_mini'ye yönlendirilmeyen bir route kalırsa sağ sidebar'ı örtmesin).
    opts.views.mini = vim.tbl_deep_extend("force", opts.views.mini or {}, {
      position = { col = 0 },
    })

    -- Varsayılanda bu tiplerin hepsi "notify" görünümüne (snacks backend, sağ üst)
    -- gidiyordu. Görünüm adını değiştirmek noice'nin kendi route tablosunu da
    -- günceller; ayrı route yazmaya gerek yok.
    opts.messages = vim.tbl_deep_extend("force", opts.messages or {}, {
      view = "notify_mini", -- :echo / echomsg / lua print / list_cmd
      view_error = "notify_mini",
      view_warn = "notify_mini",
    })
    opts.notify = vim.tbl_deep_extend("force", opts.notify or {}, {
      view = "notify_mini",
    })
    opts.lsp = vim.tbl_deep_extend("force", opts.lsp or {}, {
      message = { view = "notify_mini" },
      progress = { view = "notify_mini" }, -- "jdtls building..." satırı da aynı yığına
    })
    return opts
  end,
}
