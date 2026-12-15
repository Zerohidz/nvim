require("config.remote_clipboard").setup()
-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here
vim.opt.relativenumber = false

-- Mason'un prettier'ı `#!/usr/bin/env node` ile başlıyor; nvim tmux/fish/GUI gibi nvm'siz bir
-- ortamdan açılınca node bulunamıyor. node PATH'te yoksa nvm'in en yeni sürümünü ekle.
if vim.fn.executable("node") == 0 then
  local dirs = vim.fn.glob(vim.env.HOME .. "/.nvm/versions/node/v*/bin", false, true)
  table.sort(dirs, function(a, b)
    return vim.version.cmp(vim.version.parse(a:match("/v([%d.]+)/bin$")), vim.version.parse(b:match("/v([%d.]+)/bin$"))) < 0
  end)
  if #dirs > 0 then
    vim.env.PATH = dirs[#dirs] .. ":" .. vim.env.PATH
  end
end

-- Global indent: 4 boşluk (LazyVim default'u 2). Java dahil tüm dosyalar için geçerli;
-- jdtls formatlarken de shiftwidth'i tabSize olarak kullanır.
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.expandtab = true

-- Dosya sonunda newline yoksa ekleme (IntelliJ default'u gibi); aksi halde her kayıtta gereksiz diff çıkıyor
vim.opt.fixendofline = false

-- unnamedplus: y (normal+visual) otomatik sistem panosuna gider.
-- x/d/c/s (normal+visual) init.lua'da blackhole ("_) register'a map'li,
-- bu yüzden clipboard opt'undan etkilenmezler — hiçbir yere yazmazlar.
-- <leader>d/c/s/x ise "+ register'a sabit, bilinçli cut için hep pano'ya
-- yazar (SSH/tmux'ta remote_clipboard.lua'nın osc52/wl-copy provider'ıyla).
vim.opt.clipboard = "unnamedplus"

-- Türkçe klavye textobject fix: ı→i'den sonra İ/Ğ için yeterli süre
-- Default 300ms, 500ms ile tuş arası 500ms'e kadar olan gecikmeler çalışır
vim.opt.timeoutlen = 3000

if vim.g.neovide then
  vim.env.TERM_PROGRAM = "ghostty"
  -- Sistem fontunu omarchy'den oku, hardcode etme (omarchy font set → restart yeter)
  local font = "CaskaydiaMono Nerd Font Mono"
  if vim.fn.executable("omarchy-font-current") == 1 then
    local current = vim.fn.systemlist({ "omarchy-font-current" })[1]
    if vim.v.shell_error == 0 and current and current ~= "" then
      font = current
    end
  end
  vim.o.guifont = font .. ":h10"

  -- Ana ekran: Mac'in yerleşik ekranı -> 1.55, HiDPI harici ekran -> 1.35, 1x ekran -> 1.05.
  -- Referans menubar'lı ana ekran; <C-0> ile yeniden uygula, <C-*>/<C--> ile ince ayar yap.
  -- Not: scale sadece acilista (VimEnter) uygulanir; pencere/split degisimlerinde
  -- (orn. neo-tree acilisi) resetlenmez, manuel zoom korunur.
  local RETINA_SCALE = 1.55
  local EXTERNAL_HIDPI_SCALE = 1.35
  local FHD_SCALE = 1.05
  local LINUX_SCALE = 1.20 -- osascript yok; Linux'ta sabit scale (Hyprland kendi ölçekliyor)
  local function fit_display_scale()
    if vim.fn.has("mac") == 0 then
      vim.g.neovide_scale_factor = LINUX_SCALE
      return
    end
    local ok, out = pcall(vim.fn.system, {
      "osascript",
      "-l",
      "JavaScript",
      "-e",
      [[ObjC.import("Cocoa"); ObjC.import("CoreGraphics"); var s = $.NSScreen.screens.objectAtIndex(0); var id = s.deviceDescription.objectForKey("NSScreenNumber").unsignedIntValue; String($.CGDisplayIsBuiltin(id)) + " " + String(s.backingScaleFactor)]],
    })
    local builtin, scale = (out or ""):match("^(%d+)%s+(%d+%.?%d*)")
    if ok and builtin and scale then
      vim.g.neovide_scale_factor = builtin == "1" and RETINA_SCALE
        or (tonumber(scale) >= 2 and EXTERNAL_HIDPI_SCALE or FHD_SCALE)
    end
  end
  vim.g.neovide_scale_factor = vim.fn.has("mac") == 1 and RETINA_SCALE or LINUX_SCALE -- acilis defaultu; VimEnter'da duzeltildi
  vim.api.nvim_create_user_command("NeovideFitScale", fit_display_scale, {})
  vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = fit_display_scale })
  -- Global opacity ayrıca floatları da saydamlaştırır; sadece editör arka planını soldur.
  vim.g.neovide_opacity = 1.0
  vim.g.neovide_normal_opacity = 0.85
  vim.g.neovide_window_blurred = true -- macOS native blur fazla yoğun; wallpaper detaylarını koru
  vim.g.neovide_padding_top = 30
  vim.g.neovide_padding_bottom = 30
  vim.g.neovide_padding_left = 30
  vim.g.neovide_padding_right = 30
  vim.g.neovide_scroll_animation_far_lines = 0

  -- Neovide GUI'de host terminal yok, Neovim default ANSI palette kullanıyor.
  -- Ghostty/omarchy temasındaki paletle eşitle (ghostty.conf'tan birebir).
  vim.g.terminal_color_0 = "#3c3836"
  vim.g.terminal_color_1 = "#ea6962"
  vim.g.terminal_color_2 = "#a9b665"
  vim.g.terminal_color_3 = "#d8a657"
  vim.g.terminal_color_4 = "#7daea3"
  vim.g.terminal_color_5 = "#d3869b"
  vim.g.terminal_color_6 = "#89b482"
  vim.g.terminal_color_7 = "#d4be98"
  vim.g.terminal_color_8 = "#3c3836"
  vim.g.terminal_color_9 = "#ea6962"
  vim.g.terminal_color_10 = "#a9b665"
  vim.g.terminal_color_11 = "#d8a657"
  vim.g.terminal_color_12 = "#7daea3"
  vim.g.terminal_color_13 = "#d3869b"
  vim.g.terminal_color_14 = "#89b482"
  vim.g.terminal_color_15 = "#d4be98"
end

vim.g.autoformat = false
