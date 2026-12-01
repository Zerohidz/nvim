-- render-markdown, leaf (RivoLink/leaf) görünümüne benzetildi:
--   * başlıklarda renkli bant / ikon / işaret sütunu yok; renkli + kalın yazı, H1/H2 altında soluk çizgi
--   * ince madde işaretleri (• ◦), ince alıntı çubuğu + italik soluk metin, ☐/☑ kutular
--   * soluk tablo / kod / ayraç çizgileri
-- Leaf'in renkleri sabit (ocean teması). Burada leaf'in renk rolleri (hangi öğe mavi/yeşil/sarı)
-- korunuyor, tonlar aktif temadan alınıyor ve tema değişince (ColorScheme) yeniden hesaplanıyor.

local function hl_color(names, attr)
  for _, name in ipairs(names) do
    local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
    if ok and hl and hl[attr] then
      return hl[attr]
    end
  end
end

local function to_rgb(c)
  if type(c) == "string" then
    c = tonumber(c:sub(2), 16)
  end
  return { math.floor(c / 65536) % 256, math.floor(c / 256) % 256, c % 256 }
end

-- a: ön plan ağırlığı (0 = tamamen arka plan, 1 = tamamen ön plan). Sayı ya da "#rrggbb" alır.
local function blend(fg, bg, a)
  local f, b = to_rgb(fg), to_rgb(bg)
  local r = {}
  for i = 1, 3 do
    r[i] = math.floor(f[i] * a + b[i] * (1 - a) + 0.5)
  end
  return string.format("#%02x%02x%02x", r[1], r[2], r[3])
end

-- Leaf'in renk ROLLERİ (ocean teması: H1 mavi, H2 yeşil, H3 sarı, H4 açık mavi, kod turuncu,
-- bağlantı mavi, alıntı lavanta) korunur; TONLAR aktif temanın anlamsal gruplarından seçilir.
-- (g:terminal_color_* güvenilir değil: her tema tanımlamıyor, öncekinden kalıyor.)
local function apply_colors()
  local dark = vim.o.background == "dark"
  local bg = hl_color({ "Normal" }, "bg") or (dark and 0x1a1b26 or 0xf5f5f5)
  local fg = hl_color({ "Normal" }, "fg") or (dark and 0xd0d2da or 0x303030)
  local comment = hl_color({ "Comment" }, "fg") or blend(fg, bg, 0.55)
  local blue = hl_color({ "Function", "DiagnosticInfo" }, "fg") or fg
  local green = hl_color({ "String", "DiagnosticOk" }, "fg") or fg
  local yellow = hl_color({ "DiagnosticWarn", "WarningMsg" }, "fg") or fg
  local orange = hl_color({ "Constant", "@number" }, "fg") or yellow
  if blue == green then -- ör. gruvbox'ta Function yeşil; H1 ile H2 ayrışsın
    blue = hl_color({ "DiagnosticInfo", "Identifier" }, "fg") or blue
  end
  local set = vim.api.nvim_set_hl

  local headings = {
    blue,
    green,
    yellow,
    blend(blue, fg, 0.55), -- leaf H4: açık çelik mavisi
    blend(blue, fg, 0.35),
    blend(blue, fg, 0.2),
  }
  for level, c in ipairs(headings) do
    set(0, "RenderMarkdownH" .. level, { fg = c, bold = true })
    set(0, "@markup.heading." .. level .. ".markdown", { fg = c, bold = true })
    set(0, "LeafHeadingLine" .. level, { fg = blend(c, bg, 0.3) })
  end

  local line = blend(blue, bg, 0.35) -- tablo / ayraç / kod çerçevesi
  set(0, "RenderMarkdownTableHead", { fg = line })
  set(0, "RenderMarkdownTableRow", { fg = line })
  set(0, "RenderMarkdownDash", { fg = blend(blue, bg, 0.25) })
  set(0, "RenderMarkdownCodeBorder", { fg = blend(blue, bg, 0.25) })
  set(0, "RenderMarkdownCode", { bg = blend(fg, bg, 0.04) })
  set(0, "RenderMarkdownCodeInline", { fg = orange, bg = blend(orange, bg, 0.1) })
  set(0, "@markup.raw.markdown_inline", { fg = orange, bg = blend(orange, bg, 0.1) })

  -- bağlantı: mavi, altı çizili (leaf gibi)
  set(0, "RenderMarkdownLink", { fg = blue })
  set(0, "@markup.link.label.markdown_inline", { fg = blue, underline = true })
  set(0, "@markup.link.markdown_inline", { fg = blue, underline = true })

  set(0, "RenderMarkdownBullet", { fg = green })
  set(0, "RenderMarkdownUnchecked", { fg = blend(fg, bg, 0.4) })
  set(0, "RenderMarkdownChecked", { fg = green })

  -- alıntı: lavanta tonu (yorum rengi mavi ile karışık), italik
  local quote = blend(blue, comment, 0.35)
  for i = 1, 6 do
    set(0, "RenderMarkdownQuote" .. i, { fg = blend(quote, bg, 0.5) })
  end
  set(0, "@markup.quote.markdown", { fg = quote, italic = true })
end

-- H1/H2 altına başlık genişliğinde soluk çizgi (leaf gibi). render-markdown'ın kendi
-- "border"ı rengi başlık bandından türettiği için bant olmadan kullanılamıyor.
local heading_query
local function heading_lines(ctx)
  heading_query = heading_query
    or vim.treesitter.query.parse("markdown", "(atx_heading [(atx_h1_marker) (atx_h2_marker)] @marker heading_content: (_) @text)")
  local marks = {}
  for id, node in heading_query:iter_captures(ctx.root, ctx.buf) do
    if heading_query.captures[id] == "text" then
      local row = node:start()
      local text = vim.treesitter.get_node_text(node, ctx.buf)
      local level = node:parent():child(0):type() == "atx_h1_marker" and 1 or 2
      local width = vim.fn.strdisplaywidth(vim.trim(text))
      local virt = { { string.rep(level == 1 and "═" or "─", width), "LeafHeadingLine" .. level } }
      local next_line = vim.api.nvim_buf_get_lines(ctx.buf, row + 1, row + 2, false)[1]
      if next_line and vim.trim(next_line) == "" then
        -- alttaki boş satırın üstüne çiz (ek satır açmadan)
        marks[#marks + 1] = { conceal = false, start_row = row + 1, start_col = 0,
          opts = { virt_text = virt, virt_text_pos = "overlay" } }
      else
        marks[#marks + 1] = { conceal = false, start_row = row, start_col = 0,
          opts = { virt_lines = { virt } } }
      end
    end
  end
  return marks
end

return {
  "MeanderingProgrammer/render-markdown.nvim",
  ft = { "markdown" },
  dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-tree/nvim-web-devicons" },
  opts = {
    sign = { enabled = false },
    heading = {
      sign = false,
      icons = { "" }, -- '#' işaretleri gizlenir, yerine bir şey konmaz
      position = "inline",
      backgrounds = {}, -- renkli bant yok
      width = "block",
    },
    custom_handlers = {
      markdown = { extends = true, parse = heading_lines },
    },
    bullet = {
      icons = { "•", "◦", "▪", "▫" },
    },
    quote = {
      icon = "▏",
      repeat_linebreak = true,
    },
    dash = {
      icon = "─",
    },
    code = {
      sign = false,
      border = "thin",
      language_icon = false,
      width = "block",
      min_width = 60,
      left_pad = 1,
      right_pad = 1,
    },
    link = {
      hyperlink = "#",
      -- varsayılan "web" kuralı http bağlantılarına dünya ikonu koyuyor; leaf gibi "#"
      custom = { web = { pattern = "^http", icon = "#" } },
    },
    -- Geniş tablolarda hücreleri pencereye sığacak şekilde satırlara böler ('wrap' açık olmalı)
    pipe_table = { wrap = true, preset = "round" },
    win_options = {
      wrap = { default = vim.o.wrap, rendered = true },
    },
    checkbox = {
      unchecked = { icon = "☐ " },
      checked = { icon = "󰄲 " }, -- ☑ bu fontta renkli emoji gibi çiziliyor
      -- obsidian.nvim UI'ındaki [~] ve [!] karşılıkları (varsayılanlar: [ ] [x] [-])
      custom = {
        inprogress = { raw = "[~]", rendered = "󰥔 ", highlight = "RenderMarkdownWarn" },
        important = { raw = "[!]", rendered = "󰀦 ", highlight = "RenderMarkdownError" },
      },
    },
  },
  config = function(_, opts)
    require("render-markdown").setup(opts)
    apply_colors()
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("render_markdown_leaf_colors", { clear = true }),
      callback = function()
        -- tema kendi gruplarını kurduktan sonra üstüne yaz
        vim.schedule(apply_colors)
      end,
    })
  end,
}
