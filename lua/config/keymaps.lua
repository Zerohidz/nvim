-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

require("config.alternate_highlight").setup()

vim.keymap.set("n", "<leader>gH", function()
  require("config.codediff_commits").open(true)
end, { desc = "Dosya için commit diff’i seç" })
vim.keymap.set("n", "<leader>gl", function()
  require("config.codediff_commits").open(false)
end, { desc = "Repo için commit diff’i seç" })

-- Subword navigasyonu: ]v = ileri (e gibi, sona), [v = geri (b gibi, başa)
-- iv/av text object'iyle tutarlı. Türkçe klavyede: üv / ğv
-- PascalCase: Transformer|Maintenanc|e  Frontend|Busines|s
-- snake_case:  som|e_variabl|e
-- digit:       htt|p2x|x
--
-- İleri: subword'ün SONUNA atla  (\ze = cursor buraya düşer)
--   \l\ze\u      → küçük harf ÖNCESİ büyük harf: cursor küçük harfte  (rM → r)
--   \u\ze\u\l    → büyük-büyük-küçük: cursor 1. büyükte             (LPa → L)
--   \a\ze\d      → harf önce rakam                                   (p2  → p)
--   \d\ze\a      → rakam önce harf                                   (2x  → 2)
--   [^_]\ze_     → alt çizgi öncesi                                  (e_v → e)
--   \k\ze\>      → kelimenin son karakteri                           (end)
local _sw_end = [[\l\ze\u\|\u\ze\u\l\|\a\ze\d\|\d\ze\a\|[^_]\ze_\|\k\ze\>]]
--
-- Geri: önceki subword'ün BAŞINA atla  (\zs = cursor buraya düşer)
local _sw_bwd = [[\l\zs\u\|\u\zs\u\ze\l\|_\+\zs\k\|\a\zs\d\|\d\zs\a\|\<\zs\k]]

local function _sw_next()
  for _ = 1, vim.v.count1 do
    vim.fn.search(_sw_end, "W")
  end
end
local function _sw_prev()
  for _ = 1, vim.v.count1 do
    vim.fn.search(_sw_bwd, "bW")
  end
end

-- Terminalde: üv / ğv (langmap: ü→], ğ→[)
vim.keymap.set({ "n", "x", "o" }, "]v", _sw_next, { desc = "Next subword" })
vim.keymap.set({ "n", "x", "o" }, "[v", _sw_prev, { desc = "Prev subword" })

-- VSCodium: langmap ü→] çevirisi sonrası ] prefix state'i bekleme vscode-neovim'de
-- bozuluyor. Explicit üv/ğv tanımlamayla langmap+prefix zinciri bypass edilir.
vim.keymap.set({ "n", "x", "o" }, "üv", _sw_next, { desc = "Next subword" })
vim.keymap.set({ "n", "x", "o" }, "ğv", _sw_prev, { desc = "Prev subword" })

-- Terminal
local opts = { noremap = true, silent = true }
local terminal_agent = require("config.terminal_agent")
-- Mod değişmeden ÖNCE gerçek imleç kolonunu kaydet: t->n geçişinde nvim
-- cursor satır sonundaysa (gap pozisyonu) son karaktere clamp ediyor,
-- geçiş SONRASI okumak 1 kayık pozisyon veriyordu.
local function _save_term_cursor_and_go_normal()
  vim.b.term_cursor_line = vim.fn.line(".")
  vim.b.term_cursor_vcol = vim.fn.virtcol(".")
  return vim.api.nvim_replace_termcodes([[<C-\><C-n>]], true, true, true)
end
vim.keymap.set("t", "<C-n>", _save_term_cursor_and_go_normal, { expr = true, noremap = true })

-- Gerçek imleci (job'daki) hedef satır+ekran koluna taşır: kaydedilen pozisyonla
-- hedef arasındaki farkı önce yukarı/aşağı, sonra sol/sağ ok byte'ı olarak
-- gönderir, kaydı günceller. Çok satırlı input'ta satır atlamayı da destekler.
-- Çağıran taraf sadece _cursor_in_input_box() true ise bunu çağırır -- kutu
-- dışında (scrollback'te) kör delta göndermek Up/Down'ı claude'un prompt
-- geçmişini/agent view'i tetikleyen kısayollara çeviriyordu.
local function _real_cursor_goto(target_line, target_vcol)
  local chan = vim.b.terminal_job_id
  local saved_line = vim.b.term_cursor_line
  if not chan or not saved_line then
    return false
  end
  local line_delta = saved_line - target_line
  if line_delta ~= 0 then
    local vseq = line_delta > 0 and "\x1b[A" or "\x1b[B" -- Up/Down
    vim.api.nvim_chan_send(chan, vseq:rep(math.abs(line_delta)))
  end
  local col_delta = vim.b.term_cursor_vcol - target_vcol
  if col_delta ~= 0 then
    local seq = col_delta > 0 and "\x1b[D" or "\x1b[C"
    vim.api.nvim_chan_send(chan, seq:rep(math.abs(col_delta)))
  end
  vim.b.term_cursor_line = target_line
  vim.b.term_cursor_vcol = target_vcol
  return true
end

-- w/b/iw motion'ının sınırlarını, gerçek terminal buffer'ını hiç değiştirmeden
-- hesaplamak için: satırı tek satırlık bir scratch buffer'a kopyala, vim'in
-- kendi motion/textobject algoritmasını orda çalıştır, sonucu satırdaki byte
-- kolonlarına çevir. dw/db/diw'in davranışını simüle etmek için kullanılıyor.
local function _word_bounds(kind)
  local line = vim.fn.getline(".")
  local col = vim.fn.col(".")
  local scratch = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(scratch, 0, -1, false, { line })
  local start_col, end_col
  vim.api.nvim_buf_call(scratch, function()
    vim.api.nvim_win_set_cursor(0, { 1, col - 1 })
    if kind == "w" then
      vim.cmd("normal! w")
      local c = vim.api.nvim_win_get_cursor(0)
      start_col = col
      end_col = c[2] + 1
      if end_col <= start_col then
        end_col = #line + 1
      end
    elseif kind == "b" then
      vim.cmd("normal! b")
      local c = vim.api.nvim_win_get_cursor(0)
      start_col = c[2] + 1
      end_col = col
    elseif kind == "iw" then
      -- Visual+getpos nvim_buf_call içinde güvenilmezdi; asıl 'diw' operatörünü
      -- scratch'te çalıştırıp öncesi/sonrası satırı diff'leyerek aralığı bul.
      vim.cmd("normal! diw")
      local newline = vim.api.nvim_buf_get_lines(scratch, 0, 1, false)[1] or ""
      local maxp = math.min(#line, #newline)
      local p = 0
      while p < maxp and line:sub(p + 1, p + 1) == newline:sub(p + 1, p + 1) do
        p = p + 1
      end
      start_col = p + 1
      end_col = p + 1 + (#line - #newline)
    end
  end)
  vim.api.nvim_buf_delete(scratch, { force = true })
  if not start_col or not end_col or end_col <= start_col then
    return nil
  end
  local before = line:sub(1, start_col - 1)
  local deleted = line:sub(start_col, end_col - 1)
  return vim.fn.strdisplaywidth(before) + 1, vim.fn.strdisplaywidth(deleted)
end

-- dw/db/diw: hedef aralığa gerçek imleci taşı, o kadar Delete tuşu gönder.
local function _delete_word(kind)
  local start_vcol, width = _word_bounds(kind)
  if not start_vcol or width == 0 then
    return
  end
  if _real_cursor_goto(vim.fn.line("."), start_vcol) then
    local chan = vim.b.terminal_job_id
    vim.api.nvim_chan_send(chan, ("\x1b[3~"):rep(width))
  end
end

-- Terminal buffer'ında (bash toggleterm) o an gerçekten claude code çalışıyor
-- mu: buffer adı hep "bash" (toggleterm cmd bash, claude elle başlatılıyor),
-- o yüzden statik değil dinamik kontrol lazım: shell'in child process'lerine bak.
local function _is_claude_running()
  local chan = vim.b.terminal_job_id
  if not chan then
    return false
  end
  local ok, pid = pcall(vim.fn.jobpid, chan)
  if not ok or not pid then
    return false
  end
  -- `ps --ppid` GNU'ya özel (macOS BSD ps'te yok); bu form ikisinde de çalışır.
  local ok2, out = pcall(vim.fn.system, { "ps", "-A", "-o", "ppid=,args=" })
  if not ok2 then
    return false
  end
  for line in out:gmatch("[^\n]+") do
    local ppid, args = line:match("^%s*(%d+)%s+(.*)$")
    if tonumber(ppid) == pid and args:find("claude") then
      return true
    end
  end
  return false
end

-- Bir tuşu default nvim davranışına (remap edilmeden) geri besler.
local function _fallback(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "n", false)
end

-- Claude code'un input kutusu her zaman düz çizgilerden (─/╭╮╰╯) bir border'la
-- çizili. Cursor o border çiftinin İÇİNDE mi diye taze bakıp karar veriyoruz
-- (flag/one-shot state yerine): C-d/C-u ile eski output'a gidip geri dönülse
-- bile her i/a basışında yeniden hesaplanır, doğru sonuç verir.
local _border_re = vim.regex([[^\s*[─═╭╮╰╯┌┐└┘]\+\s*$]])
local function _line_is_border(lnum)
  local text = vim.fn.getline(lnum)
  if text == "" then
    return false
  end
  return _border_re:match_str(text) ~= nil
end
local function _cursor_in_input_box()
  local last = vim.fn.line("$")
  local bottom
  for l = last, math.max(1, last - 200), -1 do
    if _line_is_border(l) then
      bottom = l
      break
    end
  end
  if not bottom then
    return false
  end
  local top
  for l = bottom - 1, math.max(1, bottom - 200), -1 do
    if _line_is_border(l) then
      top = l
      break
    end
  end
  if not top then
    return false
  end
  local cur = vim.fn.line(".")
  return cur > top and cur < bottom
end

-- Terminal normal modda (<C-n> sonrası): claude code çalışıyorsa C-d/C-u/gg/G
-- nvim buffer'ında scrollback gezmek yerine job'a yollansın; çalışmıyorsa
-- (düz bash) nvim'in kendi default davranışına düşülür.
-- claude code: Ctrl+D/Ctrl+U scroll:halfPage (~/.claude/keybindings.json),
-- gg/G için Ctrl+Home/Ctrl+End default (scroll:top/bottom).
vim.api.nvim_create_autocmd("TermOpen", {
  desc = "Terminal normal navigation: Claude/Codex native scroll and search",
  callback = function(args)
    -- Codex/opencode fullscreen transcript sadece job üzerinde kaydırılır.
    -- Claude mevcut scrollback + job davranışını, shell Neovim defaults'ı korur.
    -- keys: claude (Codex için de PageUp/PageDown), opencode byte'ları.
    local send = function(fallback_keys, keys)
      return function()
        local agent = terminal_agent.agent()
        if agent then
          local agent_bytes = keys[agent] or keys.claude
          if type(agent_bytes) == "function" then agent_bytes = agent_bytes() end
          vim.api.nvim_chan_send(vim.b.terminal_job_id, agent_bytes)
          vim.defer_fn(function() vim.cmd("redraw!") end, 80)
          return
        end
        _fallback(fallback_keys)
        if _is_claude_running() then
          local chan = vim.b.terminal_job_id
          if chan then
            vim.api.nvim_chan_send(chan, keys.claude)
            vim.defer_fn(function()
              vim.cmd("redraw!")
            end, 80)
          end
        end
      end
    end
    local map_opts = { buffer = args.buf, noremap = true, silent = true }
    local function clear_codex_search()
      vim.b.codex_search_pid = nil
      vim.b.codex_search_phase = nil
    end
    vim.api.nvim_create_autocmd("TermClose", {
      buffer = args.buf,
      once = true,
      callback = function()
        vim.b[args.buf].codex_search_pid = nil
        vim.b[args.buf].codex_search_phase = nil
      end,
    })
    local function codex_search_active()
      if not vim.b.codex_search_pid then
        return false
      end
      local pid, tmux_send = terminal_agent.codex_pid()
      if pid ~= vim.b.codex_search_pid then
        clear_codex_search()
        return false
      end
      return true, tmux_send
    end
    local function close_codex_search(bytes)
      if not codex_search_active() then
        return false
      end
      vim.api.nvim_chan_send(vim.b.terminal_job_id, bytes)
      clear_codex_search()
      return true
    end
    for lhs, key in pairs({ n = "C-n", N = "C-p" }) do
      vim.keymap.set("n", lhs, function()
        local active, tmux_send = codex_search_active()
        if active then
          vim.b.codex_search_phase = "navigate"
          if tmux_send then
            -- tmux binds Ctrl+n globally. Send past the client key table.
            vim.fn.system(vim.list_extend(tmux_send, { key }))
          else
            vim.api.nvim_chan_send(vim.b.terminal_job_id, key == "C-n" and "\x0e" or "\x10")
          end
        else
          _fallback(lhs)
        end
      end, map_opts)
    end
    vim.keymap.set("n", "q", function()
      if not close_codex_search("\x1b") then _fallback("q") end
    end, map_opts)
    vim.keymap.set("n", "<Esc>", function()
      -- Buffer-local mapping bypasses LazyVim's global Escape/nohlsearch mapping.
      vim.v.hlsearch = 0
      if not close_codex_search("\x1b") then _fallback("<Esc>") end
    end, map_opts)
    local terminal_expr_opts = { buffer = args.buf, expr = true, noremap = true }
    vim.keymap.set("t", "<CR>", function()
      if codex_search_active() then
        -- Switch to Neovim navigation and keep Find editable for i/a.
        vim.b.codex_search_phase = "navigate"
        return vim.api.nvim_replace_termcodes([[<C-\><C-n>]], true, true, true)
      end
      return "\r"
    end, terminal_expr_opts)
    for lhs, bytes in pairs({ ["<Esc>"] = "\x1b", ["<C-c>"] = "\x03" }) do
      vim.keymap.set("t", lhs, function()
        if close_codex_search(bytes) then
          return vim.api.nvim_replace_termcodes([[<C-\><C-n>]], true, true, true)
        end
        return bytes
      end, terminal_expr_opts)
    end
    -- Ctrl+D/Ctrl+U yerine PageDown/PageUp: Claude'da default halfPage,
    -- Codex fullscreen transcript'te wheel ile yaklaşık yarım sayfa scroll. Claude'un
    -- Ctrl+U input kill-line davranışı korunur (Scroll context çakışıyordu).
    -- opencode: Ctrl+D/U uygulamadan çıkış/başka iş; native session.half.page
    -- (Ctrl+Alt+D/U), session.first (Alt+Home), session.last (Ctrl+Alt+G).
    local function codex_half_page(button)
      local height = vim.api.nvim_win_get_height(0)
      local width = vim.api.nvim_win_get_width(0)
      local wheel = string.format("\x1b[<%d;%d;%dM", button, math.max(1, math.floor(width / 2)), math.max(2, math.floor(height / 3)))
      return wheel:rep(math.max(1, math.floor((height + 3) / 6)))
    end
    vim.keymap.set("n", "<C-d>", send("<C-d>", {
      claude = "\x1b[6~", codex = function() return codex_half_page(65) end, opencode = "\x1b\x04",
    }), map_opts) -- Codex/Claude PageDown
    vim.keymap.set("n", "<C-u>", send("<C-u>", {
      claude = "\x1b[5~", codex = function() return codex_half_page(64) end, opencode = "\x1b\x15",
    }), map_opts) -- Codex/Claude PageUp
    vim.keymap.set("n", "gg", send("gg", { claude = "\x1b[1;5H", opencode = "\x1b[1;3H" }), map_opts) -- Ctrl+Home
    -- G (scroll:bottom, Ctrl+End): claude code'un bilinen bug'ı (>1 sayfa
    -- atlarsa pane blank kalıyor, upstream #71509). Workaround: force redraw
    -- hemen ardından gönder. Ctrl+L default'ta chat:clearInput olduğu için
    -- (input'u silmesin diye) app:redraw'ı ~/.claude/keybindings.json'da
    -- boş duran Ctrl+F'e bağladık, onu gönderiyoruz.
    vim.keymap.set("n", "G", function()
      local agent = terminal_agent.agent()
      if agent then
        vim.api.nvim_chan_send(vim.b.terminal_job_id, agent == "opencode" and "\x1b\x07" or "\x1b[1;5F")
        vim.defer_fn(function() vim.cmd("redraw!") end, 80)
        return
      end
      _fallback("G")
      if _is_claude_running() then
        local chan = vim.b.terminal_job_id
        if chan then
          vim.api.nvim_chan_send(chan, "\x1b[1;5F") -- Ctrl+End
          vim.defer_fn(function()
            vim.api.nvim_chan_send(chan, "\x06") -- Ctrl+F -> app:redraw
          end, 50)
        end
      end
    end, map_opts)

    -- / (langmapper ile .): claude fullscreen'de konuşma alternate screen'de, nvim
    -- buffer'ında scrollback yok → nvim araması bir şey bulamıyor. Onun yerine
    -- claude'un transcript modunu (Ctrl+o) açıp kendi aramasını (/) başlat ve
    -- terminal moduna geç ki yazılanlar claude'a gitsin (Enter kabul, n/N, q çıkış).
    -- tmux'taki karşılığı: ~/.config/tmux/tmux.conf claude-nav ".".
    local search = function(fallback_keys)
      local codex_pid = terminal_agent.codex_pid()
      if codex_pid then
        vim.b.codex_search_pid = codex_pid
        vim.b.codex_search_phase = "query"
        vim.api.nvim_chan_send(vim.b.terminal_job_id, "\x1bOR") -- F3: native fullscreen search
        vim.cmd("startinsert")
        return
      end
      if not _is_claude_running() then
        _fallback(fallback_keys)
        return
      end
      local chan = vim.b.terminal_job_id
      vim.api.nvim_chan_send(chan, "\x0f") -- Ctrl+O -> transcript mode
      vim.defer_fn(function()
        vim.api.nvim_chan_send(chan, "/")
      end, 50)
      vim.cmd("startinsert")
    end
    vim.keymap.set("n", "/", function() search([[/\V]]) end, map_opts)
    -- Direct dot works even when langmap is disabled. Shell retains repeat.
    vim.keymap.set("n", ".", function() search(".") end, map_opts)

    -- i/a (langmapper ile ı/a): insert'e dönmeden önce gerçek imleci şu anki
    -- nvim cursor kolonuna taşı. a, i'nin bir sağına geçer (append semantiği).
    -- SADECE cursor input kutusunun (border çizgileri arası) İÇİNDEYSE düzeltme
    -- gönderilir (gg/G/C-d/C-u ile eski output'a gidilip orda kalınmışsa hiç
    -- deneme -- kutu dışına kör delta göndermek Up/Down'ı önceki prompt/agent
    -- view tetikleyicisine çeviriyordu). Kutu içindeyken eski (kanıtlanmış,
    -- kör tek-seferlik) delta yöntemi kullanılır -- bkz. _real_cursor_goto notu.
    vim.keymap.set("n", "i", function()
      local agent = terminal_agent.agent()
      if agent then
        if agent == "codex" and codex_search_active() then vim.b.codex_search_phase = "query" end
        vim.cmd("startinsert")
        return
      end
      if not _is_claude_running() then
        _fallback("i")
        return
      end
      if _cursor_in_input_box() then
        _real_cursor_goto(vim.fn.line("."), vim.fn.virtcol("."))
      end
      vim.cmd("startinsert")
      vim.b.term_cursor_line = vim.fn.line(".")
      vim.b.term_cursor_vcol = vim.fn.virtcol(".")
    end, map_opts)
    vim.keymap.set("n", "a", function()
      local agent = terminal_agent.agent()
      if agent then
        if agent == "codex" and codex_search_active() then vim.b.codex_search_phase = "query" end
        vim.cmd("startinsert")
        return
      end
      if not _is_claude_running() then
        _fallback("a")
        return
      end
      if _cursor_in_input_box() then
        _real_cursor_goto(vim.fn.line("."), vim.fn.virtcol(".") + 1)
      end
      vim.cmd("startinsert")
      vim.b.term_cursor_line = vim.fn.line(".")
      vim.b.term_cursor_vcol = vim.fn.virtcol(".")
    end, map_opts)

    -- x: cursor'daki karakteri gerçek input'ta sil (insert'e geçmez).
    vim.keymap.set("n", "x", function()
      if not _is_claude_running() then
        _fallback("x")
        return
      end
      if _real_cursor_goto(vim.fn.line("."), vim.fn.virtcol(".")) then
        vim.api.nvim_chan_send(vim.b.terminal_job_id, "\x1b[3~")
      end
    end, map_opts)

    -- dw/db/diw: vim'in kendi word motion/textobject'ini simüle edip
    -- gerçek input'ta o kadar Delete tuşuyla siler (insert'e geçmez).
    vim.keymap.set("n", "dw", function()
      if not _is_claude_running() then
        _fallback("dw")
        return
      end
      _delete_word("w")
    end, map_opts)
    vim.keymap.set("n", "db", function()
      if not _is_claude_running() then
        _fallback("db")
        return
      end
      _delete_word("b")
    end, map_opts)
    vim.keymap.set("n", "diw", function()
      if not _is_claude_running() then
        _fallback("diw")
        return
      end
      _delete_word("iw")
    end, map_opts)
  end,
})

-- Insert modunda da Ctrl-H/J/K/L ile komşu pencereye geç.
-- Yazi terminal modundaki istisnayı terminal_passthrough buffer bazında yönetir.
if not vim.g.neovide then
  for key, label in pairs({ h = "Sol", j = "Alt", k = "Üst", l = "Sağ" }) do
    vim.keymap.set("n", "<C-" .. key .. ">", function()
      local target = vim.fn.win_getid(vim.fn.winnr(key))
      if target ~= 0 then vim.api.nvim_set_current_win(target) end
    end, { silent = true, desc = label .. " pencereye geç" })
  end
end
vim.keymap.set("i", "<C-h>", [[<Esc><C-w>h]], opts)
vim.keymap.set("i", "<C-j>", [[<Esc><C-w>j]], opts)
vim.keymap.set("i", "<C-k>", [[<Esc><C-w>k]], opts)
vim.keymap.set("i", "<C-l>", [[<Esc><C-w>l]], opts)

-- Terminal modundayken doğrudan pencere değiştirme
vim.keymap.set("t", "<C-h>", [[<C-\><C-n><C-w>h]], opts)
vim.keymap.set("t", "<C-j>", [[<C-\><C-n><C-w>j]], opts)
vim.keymap.set("t", "<C-k>", [[<C-\><C-n><C-w>k]], opts)
vim.keymap.set("t", "<C-l>", [[<C-\><C-n><C-w>l]], opts)

-- Neovide'da önce nvim penceresini dene; kenarda Yabai penceresine geç.
if vim.g.neovide then
  for key, direction in pairs({ h = "west", j = "south", k = "north", l = "east" }) do
    vim.keymap.set({ "n", "i", "t" }, "<C-" .. key .. ">", function()
      require("config.window_navigation").move(key, direction)
    end, { silent = true, desc = "Pencere odağını değiştir" })
  end
end

-- 1 Numaralı Terminal (<C-t>)
vim.keymap.set({ "n", "t" }, "<C-t>", "<cmd>1ToggleTerm<CR>", { noremap = true, silent = true, desc = "Terminal 1" })

-- 2 Numaralı Terminal (<C-.>)
vim.keymap.set({ "n", "t" }, "<C-.>", "<cmd>2ToggleTerm<CR>", { noremap = true, silent = true, desc = "Terminal 2" })

-- (Opsiyonel) Klavye <C-/> tuşunu da aynı yere yolluyorsa (LazyVim varsayılanı için):
vim.keymap.set({ "n", "t" }, "<C-/>", "<cmd>2ToggleTerm<CR>", { noremap = true, silent = true, desc = "Terminal 2" })

-- 3 Numaralı Terminal (<C-,> yani Ctrl + Virgül)
vim.keymap.set({ "n", "t" }, "<C-,>", "<cmd>3ToggleTerm<CR>", { noremap = true, silent = true, desc = "Terminal 3" })

-- Neovide: Hyprland Super+V → Shift+Insert gönderir, terminal bunu paste'e çevirirdi
-- Neovide ise Shift+Insert'i handle etmez, explicit map lazım
if vim.g.neovide then
  vim.keymap.set({ "n", "v", "i", "c", "t" }, "<D-w>", "<cmd>confirm qall<CR>", { noremap = true, silent = true, desc = "Close window (Neovide)" })
  local paste = require("config.terminal_clipboard").paste
  -- macOS: Command+V, Neovide tarafından <D-v> olarak iletilir.
  vim.keymap.set({ "n", "v", "i", "c", "t" }, "<D-v>", paste, { noremap = true, silent = true, desc = "Paste (Neovide)" })
  -- Super+V (Hyprland → Shift+Insert olarak gelir)
  vim.keymap.set({ "n", "v", "i", "c", "t" }, "<S-Insert>", paste, { noremap = true, silent = true, desc = "Paste (Neovide)" })
  -- macOS Türkçe Q: "[" ve "]" Option+8/9 ile yazılıyor. Option basılıyken gelen boşluk
  -- <M-Space> olur; insert modda eşleşmesiz Alt+tuş = <Esc>+tuş sayıldığı için "- [ ] "
  -- yazarken insert'ten çıkılıyordu (makro kaydında da bozuk Esc kalıyordu).
  vim.keymap.set({ "i", "c" }, "<M-Space>", " ", { noremap = true, desc = "Option+Space = boşluk" })

  -- Super+C (Hyprland → Ctrl+Insert olarak gelir): seçimi sistem panosuna kopyala
  vim.keymap.set("v", "<C-Insert>", '"+y', { noremap = true, silent = true, desc = "Copy (Neovide)" })

  -- Super+V'nin Shift+Insert olarak gelmesi, ~/.config/hypr/hyprland.lua'da neovide'ye
  -- "terminal" tag'i verilmesine bağlı (Omarchy universal clipboard tag'e bakıyor).
  -- Tag yoksa Ctrl+V gelir. toggleterm'in "t" modunda Ctrl+V job'a ^V olarak gidiyordu,
  -- bu map orada da paste yapsın diye.
  vim.keymap.set("t", "<C-v>", paste, { noremap = true, silent = true, desc = "Paste (Neovide terminal mode)" })

  -- Command+Backspace: sadece normal arka planın şeffaflığını aç/kapa.
  local transparent_opacity = 0.85
  vim.keymap.set({ "n", "i", "v", "c", "t" }, "<D-BS>", function()
    local opaque = (vim.g.neovide_normal_opacity or transparent_opacity) >= 1.0
    vim.g.neovide_normal_opacity = opaque and transparent_opacity or 1.0
    vim.notify("Neovide transparency: " .. (opaque and "açık" or "kapalı"))
  end, { noremap = true, silent = true, desc = "Toggle transparency (Neovide)" })

  -- Shift+Enter: insert modda normal newline
  vim.keymap.set("i", "<S-CR>", "<CR>", { noremap = true, silent = true, desc = "Shift+Enter newline" })
  -- Codex: Alt+Enter newline, tmux extended-key negotiation gerektirmez.
  vim.keymap.set("t", "<S-CR>", function()
    local chan = vim.b.terminal_job_id
    if chan then
      local bytes = terminal_agent.is_codex_running() and "\x1b\r" or "\x1b[13;2u"
      vim.api.nvim_chan_send(chan, bytes)
    end
  end, { noremap = true, silent = true, desc = "Shift+Enter newline (terminal)" })

  -- Avoid macOS desktop-switch shortcuts on Ctrl+Left/Right: Karabiner
  -- sends private function keys for Ctrl+Option+H/L and their Shift variants.
  for key, target in pairs({ ["<F17>"] = "<C-Left>", ["<F18>"] = "<C-Right>",
    ["<F19>"] = "<C-S-Left>", ["<F20>"] = "<C-S-Right>" }) do
    vim.keymap.set({ "n", "x", "o", "i", "c", "t" }, key, target,
      { remap = true, silent = true, desc = "Word navigation (Neovide)" })
  end

  -- Zoom (font + pencere birlikte büyür/küçülür): neovide_scale_factor tüm
  -- UI'yi ölçekliyor, numpad + gerektirmeyen <C-=>/<C--> art arda hızlı basılabilir.
  local function _zoom(delta)
    local scale = (vim.g.neovide_scale_factor or 1.0) + delta
    vim.g.neovide_scale_factor = math.max(0.3, math.min(3.0, scale))
  end
  local zoom_opts = { noremap = true, silent = true }
  vim.keymap.set({ "n", "i", "v", "t" }, "<C-=>", function() _zoom(0.05) end,
    vim.tbl_extend("force", zoom_opts, { desc = "Neovide zoom in" }))
  vim.keymap.set({ "n", "i", "v", "t" }, "<C-*>", function() _zoom(0.05) end,
    vim.tbl_extend("force", zoom_opts, { desc = "Neovide zoom in" }))
  vim.keymap.set({ "n", "i", "v", "t" }, "<C-->", function() _zoom(-0.05) end,
    vim.tbl_extend("force", zoom_opts, { desc = "Neovide zoom out" }))
  vim.keymap.set({ "n", "i", "v", "t" }, "<C-0>", "<cmd>NeovideFitScale<CR>",
    vim.tbl_extend("force", zoom_opts, { desc = "Neovide fit scale to display" }))
end


-- <leader>cf: IntelliJ ile formatlanan projelerde (config/format_projects.lua) async — IntelliJ birkaç saniye
-- sürebilir, nvim donmasın; beklerken dosya değişirse conform sonucu uygulamaz. Diğerlerinde LazyVim default'u.
vim.keymap.set("n", "<leader>cf", function()
  if require("config.format_projects").get(vim.api.nvim_buf_get_name(0)) then
    require("conform").format({ async = true })
  else
    LazyVim.format({ force = true })
  end
end, { desc = "Format" })

-- Sadece dosya adını kopyalar (Örn: index.js)
vim.keymap.set('n', '<leader>yf', function()
  vim.fn.setreg('+', require('config.buffer_path').expand(':t'))
end, { desc = 'Dosya adını kopyala' })

-- Geçerli çalışma dizinine göre dosya yolunu kopyalar.
vim.keymap.set('n', '<leader>yp', function()
  local relative_path = require('config.buffer_path').expand(':.')
  vim.fn.setreg('+', relative_path)
  print("Kopyalanan yol (CWD): " .. relative_path)
end, { desc = 'Dosya yolunu kopyala' })


-- Manual: <leader>K (LazyVim Keywordprg → :Man <cword>). <leader>k/j multicursor'da.

-- Arama: default düz metin (\V = very nomagic, sadece \ özel kalır).
-- . (langmap → /) ve : (langmap → ?) da bu map'lere düşer.
vim.keymap.set({ "n", "x", "o" }, "/", [[/\V]], { desc = "Search forward (literal)" })
vim.keymap.set({ "n", "x", "o" }, "?", [[?\V]], { desc = "Search backward (literal)" })

-- Arama satırındayken <C-x>: düz metin <-> regex arası geçiş (baştaki \V'yi
-- ekler/kaldırır, imleç yazdığın yerde kalır).
vim.keymap.set("c", "<C-x>", function()
  local t = vim.fn.getcmdtype()
  if t ~= "/" and t ~= "?" then
    return
  end
  local line, pos = vim.fn.getcmdline(), vim.fn.getcmdpos()
  if line:sub(1, 2) == [[\V]] then
    vim.fn.setcmdline(line:sub(3), math.max(1, pos - 2))
  else
    vim.fn.setcmdline([[\V]] .. line, pos + 2)
  end
end, { desc = "Toggle literal/regex search" })

-- mini.pairs arama satırında ( [ { " ' kapatmasın (: komut satırında aynen devam).
-- LazyVim'in <leader>up toggle'ı vim.g'yi kullanıyor, onu bozmamak için buffer
-- değişkeni kullanıp çıkışta eski değeri geri koyuyoruz.
vim.api.nvim_create_autocmd("CmdlineEnter", {
  pattern = { "/", "?" },
  callback = function()
    vim.b._minipairs_prev = vim.b.minipairs_disable
    vim.b.minipairs_disable = true
  end,
})
vim.api.nvim_create_autocmd("CmdlineLeave", {
  pattern = { "/", "?" },
  callback = function()
    vim.b.minipairs_disable = vim.b._minipairs_prev
    vim.b._minipairs_prev = nil
  end,
})
-- <leader>sg (snacks picker input) ve <leader>sr (grug-far) arama kutularında da.
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "snacks_picker_input", "grug-far" },
  callback = function()
    vim.b.minipairs_disable = true
  end,
})
