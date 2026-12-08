-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

-- "white" temasında diff arkaplanları (unified.nvim vs.) okunmuyor; GitHub light renkleriyle override et
local function white_diff_colors()
	vim.api.nvim_set_hl(0, "DiffAdd", { bg = "#dafbe1" })
	vim.api.nvim_set_hl(0, "DiffDelete", { bg = "#ffebe9" })
end

vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("white_diff_colors", { clear = true }),
	pattern = "white",
	callback = white_diff_colors,
})

-- autocmds.lua VeryLazy'de yüklendiği için colorscheme çoktan uygulanmış olabilir
if vim.g.colors_name == "white" then
	white_diff_colors()
end

-- nvim dizin üstünde açılınca (nvim .) boş [No Name] buffer oluşuyor (netrw kapalı,
-- neo-tree devralıyor). 'hidden' açık olduğu için bu boş buffer terk edilince silinmiyor,
-- ilk dosya açılınca bufferline'da fazladan sekme olarak kalıyor.
-- Upstream: https://github.com/neovim/neovim/issues/17841 (workaround 'nohidden' burda
-- istenmiyor, 'hidden' genel olarak lazım) -> hedefli fix: sadece o boş buffer'ı,
-- başka gerçek bir dosya buffer'ı açılınca sil.
vim.api.nvim_create_autocmd("BufAdd", {
	group = vim.api.nvim_create_augroup("kill_stray_empty_buffer", { clear = true }),
	callback = function(args)
		if vim.bo[args.buf].buftype ~= "" or vim.api.nvim_buf_get_name(args.buf) == "" then
			return
		end
		-- Ertelenir ve sadece hiçbir pencerede görünmeyen buffer silinir: aksi halde
		-- pencere kuran eklentilerin (DiffBandit vb.) ortasında E814 veriyordu.
		vim.schedule(function()
			for _, buf in ipairs(vim.api.nvim_list_bufs()) do
				local name = vim.api.nvim_buf_get_name(buf)
				if
					buf ~= args.buf
					and vim.api.nvim_buf_is_loaded(buf)
					and vim.bo[buf].buftype == ""
					and (name == "" or vim.fn.isdirectory(name) == 1)
					and not vim.bo[buf].modified
					and vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "" })
					and #vim.fn.win_findbuf(buf) == 0
				then
					pcall(vim.api.nvim_buf_delete, buf, { force = true })
				end
			end
		end)
	end,
})

-- Geçici boş buffer bir pencerede başka buffer ile değiştirildiğinde de temizle.
-- BufAdd her zaman tetiklenmez (ör. zaten var olan terminal bufferına geçiş).
vim.api.nvim_create_autocmd("BufHidden", {
	group = vim.api.nvim_create_augroup("kill_hidden_empty_buffer", { clear = true }),
	callback = function(args)
		vim.schedule(function()
			local buf = args.buf
			if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then return end
			if vim.api.nvim_buf_get_name(buf) ~= "" or vim.bo[buf].buftype ~= "" or vim.bo[buf].modified
				or #vim.fn.win_findbuf(buf) > 0 then return end
			local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
			if #lines == 1 and lines[1] == "" then
				pcall(vim.api.nvim_buf_delete, buf, { force = true })
			end
		end)
	end,
})

-- mksession CodeDiff'in geçici tablarını kaydeder, ancak CodeDiff durumunu
-- geri yükleyemez. Oturum açıldığında yalnız tamamen boş tabları kaldır.
vim.api.nvim_create_autocmd("SessionLoadPost", {
	group = vim.api.nvim_create_augroup("session_empty_tabs", { clear = true }),
	callback = function()
		for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
			local wins = vim.api.nvim_tabpage_list_wins(tab)
			if #vim.api.nvim_list_tabpages() > 1 and #wins == 1 then
				local buf = vim.api.nvim_win_get_buf(wins[1])
				if vim.api.nvim_buf_get_name(buf) == "" and vim.bo[buf].buftype == ""
					and not vim.bo[buf].modified
					and vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "" }) then
					vim.cmd(vim.api.nvim_tabpage_get_number(tab) .. "tabclose")
				end
			end
		end
	end,
})

-- Yazi nvim terminalinde çalışırken <C-h> gibi nvim'in çaldığı Ctrl tuşlarını yazi'ye
-- geri veren buffer-local override'ları kurar (yazi yokken davranış değişmez).
require("config.terminal_passthrough").setup()

-- Markdown buffer'larında sağ split'te canlı leaf önizlemesi (<leader>mp aç/kapat).
require("config.leaf_preview").setup()

-- persistence.nvim çıkışta oturumu kaydederken geçici klasördeki dosyaları (nvim /tmp/x.xml,
-- test/script çalıştırmaları) arglist'e ve buffer listesine yazıyor; sonraki açılışta o dosya
-- (ör. t.xml) hayalet buffer olarak geri geliyordu. Kayıttan hemen önce bunları ayıkla.
-- Başsız (UI'sız) çalıştırmalar gerçek oturumu ezmesin diye hiç buffer bırakma
-- (persistence boş oturumu kaydetmez, need=1).
vim.api.nvim_create_autocmd("User", {
	group = vim.api.nvim_create_augroup("persistence_skip_temp", { clear = true }),
	pattern = "PersistenceSavePre",
	callback = function()
		local headless = #vim.api.nvim_list_uis() == 0
		local temp_roots = { "/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/" }
		if vim.env.TMPDIR and vim.env.TMPDIR ~= "" then
			table.insert(temp_roots, (vim.env.TMPDIR:gsub("/*$", "/")))
		end
		local function is_temp(name)
			for _, root in ipairs(temp_roots) do
				if name:sub(1, #root) == root then return true end
			end
			return false
		end
		for _, arg in ipairs(vim.fn.argv()) do
			local full = vim.fn.fnamemodify(arg, ":p")
			if headless or is_temp(full) then pcall(vim.cmd, "silent! argdelete " .. vim.fn.fnameescape(arg)) end
		end
		for _, buf in ipairs(vim.api.nvim_list_bufs()) do
			local name = vim.api.nvim_buf_get_name(buf)
			if name ~= "" and (headless or is_temp(name)) then
				pcall(vim.api.nvim_buf_delete, buf, { force = true })
			end
		end
	end,
})

-- DBUI ve CodeDiff panelleri dosya buffer'larından ayrı tuşlara sahiptir.
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("shared_sidebar_search", { clear = true }),
  pattern = { "dbui", "codediff-explorer" },
  callback = function(event)
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(event.buf) then
        if vim.bo[event.buf].filetype == "dbui" then
          require("config.sidebar").setup_buffer(event.buf)
        else
          require("config.sidebar").text_search(event.buf)
        end
      end
    end)
  end,
})
