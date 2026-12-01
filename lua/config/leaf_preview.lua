-- Markdown dosyaları için aynı Neovim içinde, sağ split'te canlı leaf önizlemesi.
--
-- Nasıl çalışır:
--   * Bir .md buffer'ına girince (pencere yeterince genişse) sağda bir terminal split açılır,
--     içinde `leaf --watch <geçici dosya>` çalışır. Odak düzenleme penceresinde kalır.
--   * Buffer içeriği her değişiklikte (kaydetmeden) geçici dosyaya yazılır; leaf --watch
--     bunu görüp yeniden çizer. Gerçek dosyaya sen :w demeden dokunulmaz.
--   * Başka bir md buffer'ına geçince önizleme o dosyaya döner. md olmayan bir buffer'a
--     geçince panel yerinde kalır, md'ye dönünce güncellenir.
--   * <leader>mp: bu oturum için aç/kapat (kapatınca otomatik açılma da durur).
--   * Önizlemeye girip leaf tuşlarını kullanmak için: <C-w>l (t = içindekiler, / arama).
--     Leaf'ten `q` ile çıkılırsa panel kapanır.
--
-- Not: kaydırma eşlemesi yok (leaf'in dışarıdan kontrol arayüzü yok).

local M = {}

local MIN_COLUMNS = 120 -- bundan dar pencerede otomatik açma
local WIDTH_RATIO = 0.45
local DEBOUNCE_MS = 120

-- Otomatik açılma kapalı: render-markdown leaf görünümüne benzetildi, leaf isteğe bağlı (<leader>mp).
local enabled = false
local state = { win = nil, buf = nil, job = nil, source = nil, tmp = nil }
local tmpdir = vim.fn.stdpath("run") .. "/leaf-preview"
local timer = nil

local function is_markdown(buf)
  return vim.api.nvim_buf_is_valid(buf)
    and vim.bo[buf].filetype == "markdown"
    and vim.bo[buf].buftype == ""
end

local function win_valid()
  return state.win and vim.api.nvim_win_is_valid(state.win)
end

local function tmp_path(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local base = name ~= "" and vim.fn.fnamemodify(name, ":t") or ("buffer-" .. buf .. ".md")
  return string.format("%s/%d-%s", tmpdir, buf, base)
end

local function write_tmp(buf)
  if not state.tmp or state.source ~= buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.fn.writefile(vim.api.nvim_buf_get_lines(buf, 0, -1, false), state.tmp)
end

local function stop_job()
  if state.job then
    pcall(vim.fn.jobstop, state.job)
    state.job = nil
  end
end

function M.close()
  stop_job()
  if win_valid() then
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
  end
  state.win, state.buf, state.source, state.tmp = nil, nil, nil, nil
end

-- buf için önizlemeyi (yeniden) başlatır; odak çağıran pencerede kalır.
local function show(buf)
  if state.source == buf and win_valid() and state.job then
    return
  end
  local editor_win = vim.api.nvim_get_current_win()
  vim.fn.mkdir(tmpdir, "p")
  state.source = buf
  state.tmp = tmp_path(buf)
  write_tmp(buf)

  stop_job()
  local old_buf = state.buf
  if not win_valid() then
    local width = math.floor(vim.o.columns * WIDTH_RATIO)
    state.win = vim.api.nvim_open_win(0, false, { split = "right", win = -1, width = width })
    vim.wo[state.win].winfixwidth = true
  end

  state.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[state.buf].bufhidden = "wipe"
  vim.api.nvim_win_set_buf(state.win, state.buf)
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = "no",
                          foldcolumn = "0", statuscolumn = "", spell = false, list = false,
                          -- leaf imleci satırın sağ ucunda tutuyor; terminal modundan çıkınca
                          -- LazyVim'in sidescrolloff=8'i görünümü sağa kaydırıyordu.
                          sidescrolloff = 0, scrolloff = 0 }) do
    vim.wo[state.win][opt] = val
  end
  if old_buf and vim.api.nvim_buf_is_valid(old_buf) then
    pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
  end

  local job_buf = state.buf
  vim.api.nvim_buf_call(job_buf, function()
    state.job = vim.fn.jobstart({ "leaf", "--watch", state.tmp }, {
      term = true,
      on_exit = function()
        vim.schedule(function()
          -- leaf içinden q ile çıkıldıysa paneli kapat (yeniden başlatma sırasında değil)
          if state.buf == job_buf then
            M.close()
          end
        end)
      end,
    })
  end)
  vim.b[job_buf].leaf_preview = true
  vim.keymap.set("t", "<C-w>h", [[<C-\><C-n><C-w>h]], { buffer = job_buf, desc = "Düzenleyiciye dön" })
  vim.keymap.set("n", "q", M.toggle, { buffer = job_buf, desc = "Leaf önizlemeyi kapat" })
  vim.api.nvim_create_autocmd("WinEnter", {
    buffer = job_buf,
    callback = function() vim.cmd("startinsert") end,
  })

  if vim.api.nvim_win_is_valid(editor_win) then
    vim.api.nvim_set_current_win(editor_win)
  end
end

function M.toggle()
  if win_valid() then
    enabled = false
    M.close()
    vim.notify("Leaf önizleme kapalı (<leader>mp ile aç)")
  else
    enabled = true
    local buf = vim.api.nvim_get_current_buf()
    if is_markdown(buf) then
      show(buf)
    end
  end
end

function M.setup()
  if vim.fn.executable("leaf") ~= 1 then
    return
  end
  local group = vim.api.nvim_create_augroup("LeafPreview", { clear = true })

  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(ev)
      if not enabled or not is_markdown(ev.buf) then
        return
      end
      if vim.api.nvim_get_current_win() == state.win then
        return
      end
      -- float, diff, sidebar vb. pencerelerde açma
      local cfg = vim.api.nvim_win_get_config(0)
      if cfg.relative ~= "" or vim.wo.diff then
        return
      end
      if not win_valid() and vim.o.columns < MIN_COLUMNS then
        return
      end
      show(ev.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    callback = function(ev)
      if ev.buf ~= state.source then
        return
      end
      timer = timer or vim.uv.new_timer()
      timer:stop()
      timer:start(DEBOUNCE_MS, 0, vim.schedule_wrap(function() write_tmp(ev.buf) end))
    end,
  })

  -- Kaynak buffer kapanınca ya da önizleme son pencere kalınca kapat
  vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
    group = group,
    callback = function(ev)
      if ev.buf == state.source then
        M.close()
      end
    end,
  })
  -- Son normal pencere kapanırken önizlemeyi de kapat ki :q nvim'den çıksın
  -- (float'lar — bildirimler vb. — sayılmaz).
  vim.api.nvim_create_autocmd("QuitPre", {
    group = group,
    callback = function()
      if not win_valid() or vim.api.nvim_get_current_win() == state.win then
        return
      end
      local others = 0
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if w ~= state.win and vim.api.nvim_win_get_config(w).relative == "" then
          others = others + 1
        end
      end
      if others <= 1 then
        M.close()
      end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.close })

  vim.keymap.set("n", "<leader>mp", M.toggle, { desc = "Leaf markdown önizleme aç/kapat" })
end

return M
