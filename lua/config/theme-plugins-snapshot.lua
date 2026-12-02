-- Omarchy temalarının getirdiği nvim tema eklentilerinin sabit listesi.
-- Omarchy olmayan makinelerde (Windows, macOS) ~/.config/omarchy/themes yok; tema eklentileri
-- buradan yüklenir ki :ThemeMode ve kayıtlı tema orada da çalışsın. Omarchy'de bu liste
-- canlı tema klasörleriyle birleşir (tekrar edenler bir kez yüklenir).
-- Yenilemek (Omarchy makinesinde):
--   nvim --headless -c 'lua for _,sp in ipairs(require("config.omarchy-themes").theme_specs()) do for _,s in ipairs(sp) do if s[1] and s[1]~="LazyVim/LazyVim" then io.stdout:write(s[1].." "..(s.name or "").."\n") end end end' -c qa | sort -u
return {
	{ "bjarneo/aether.nvim", name = "aether" },
	{ "bjarneo/hackerman.nvim" },
	{ "catppuccin/nvim", name = "catppuccin" },
	{ "EdenEast/nightfox.nvim" },
	{ "ellisonleao/gruvbox.nvim" },
	{ "ficcdaf/ashen.nvim" },
	{ "folke/tokyonight.nvim" },
	{ "kepano/flexoki-neovim" },
	{ "neanias/everforest-nvim" },
	{ "OldJobobo/retro-82.nvim" },
	{ "omacom-io/lumon.nvim" },
	{ "rebelot/kanagawa.nvim" },
	{ "rose-pine/neovim", name = "rose-pine" },
	{ "tahayvr/matteblack.nvim" },
}
