local M = {}
local grip_tab, editor_tab

function M.toggle_workspace()
  local current = vim.api.nvim_get_current_tabpage()
  local function has_grip(tab)
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.api.nvim_buf_get_name(buf):match("^grip://") then return true end
    end
    return false
  end
  if not grip_tab or not vim.api.nvim_tabpage_is_valid(grip_tab) or not has_grip(grip_tab) then
    grip_tab = nil
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
      if has_grip(tab) then grip_tab = tab; break end
    end
  end
  if not grip_tab then
    vim.cmd.GripToggle()
  elseif current == grip_tab then
    if editor_tab and vim.api.nvim_tabpage_is_valid(editor_tab) and editor_tab ~= grip_tab then
      vim.api.nvim_set_current_tabpage(editor_tab)
    else
      vim.cmd.tabnew()
      editor_tab = vim.api.nvim_get_current_tabpage()
    end
  else
    editor_tab = current
    vim.api.nvim_set_current_tabpage(grip_tab)
  end
end

function M.setup()
  require("config.grip_keychain").setup()
  require("config.grip_postgres_fk").setup()
  local view = require("dadbod-grip.view")
  -- DISTINCT over an entire remote table can block every cell edit for seconds.
  -- Use already cached enum hints without starting synchronous database queries.
  view.enum_hint_values = function(session, col_name)
    local table_name = session and session.state and session.state.table_name
    local cache = table_name and session.enum_cache and session.enum_cache[table_name]
    return cache and cache[col_name] or nil
  end
  local filters = require("dadbod-grip.view.keymaps_sort_filter")
  local setup_filters = filters.setup
  filters.setup = function(bufnr, ctx)
    local kmap = ctx.kmap
    ctx.kmap = function(action, callback, desc)
      if action ~= "grid_filter_where" then return kmap(action, callback, desc) end
      kmap(action, function()
        local column = ctx.cursor_column()
        local session = ctx.session()
        local column_type
        for _, info in ipairs(session and session._column_info or {}) do
          if info.column_name == column then column_type = (info.data_type or ""):lower(); break end
        end
        local quoted = column_type and (column_type:find("char", 1, true)
          or column_type:find("text", 1, true) or column_type:find("uuid", 1, true)
          or column_type:find("date", 1, true) or column_type:find("time", 1, true))
        local ui = require("dadbod-grip.ui")
        local input = ui.input
        ui.input = function(opts)
          if column then
            opts.default = require("dadbod-grip.sql").quote_column(column) .. " = " .. (quoted and "''" or "")
            if quoted then
              vim.api.nvim_create_autocmd("CmdlineEnter", {
                once = true,
                callback = function()
                  vim.schedule(function()
                    if vim.fn.getcmdtype() == "@" then vim.fn.setcmdpos(#opts.default) end
                  end)
                end,
              })
            end
          end
          return input(opts)
        end
        local ok, err = pcall(callback)
        ui.input = input
        if not ok then error(err) end
      end, desc)
    end
    setup_filters(bufnr, ctx)
    ctx.kmap = kmap
  end
  local data = require("dadbod-grip.data")
  local schema = require("dadbod-grip.schema")
  local pending_columns = {}
  local stripe_ns = vim.api.nvim_create_namespace("GripRowStripes")
  local column_ns = vim.api.nvim_create_namespace("GripColumnColors")
  local palette = { "DiagnosticInfo", "DiagnosticHint", "DiagnosticWarn", "DiagnosticOk", "DiagnosticError", "Special" }
  local function stripe_color()
    local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
    local background = normal.bg or (vim.o.background == "light" and 0xffffff or 0x1e1e1e)
    local function luminance(color)
      local function channel(shift)
        local v = bit.band(bit.rshift(color, shift), 255) / 255
        return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
      end
      return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    end
    local bg_lum = luminance(background)
    local function ensure_contrast(color)
      local fg = color or normal.fg or 0xcccccc
      local target = bg_lum < 0.18 and 255 or 0
      for step = 0, 100 do
        local function component(shift)
          local v = bit.band(bit.rshift(fg, shift), 255)
          return math.floor(v + (target - v) * step / 100 + 0.5)
        end
        local candidate = component(16) * 65536 + component(8) * 256 + component(0)
        local l = luminance(candidate)
        if (math.max(l, bg_lum) + 0.05) / (math.min(l, bg_lum) + 0.05) >= 5 then return candidate end
      end
      return target == 255 and 0xffffff or 0
    end
    for i, source in ipairs(palette) do
      local color = vim.api.nvim_get_hl(0, { name = source, link = false })
      vim.api.nvim_set_hl(0, "GripColumnColor" .. i, { fg = ensure_contrast(color.fg) })
    end
    local null = vim.api.nvim_get_hl(0, { name = "GripNull", link = false })
    if null.fg then null.fg = ensure_contrast(null.fg); vim.api.nvim_set_hl(0, "GripNull", null) end
    local cursor = vim.api.nvim_get_hl(0, { name = "CursorLine", link = false })
    local bg = normal.bg or 0x1e1e1e
    local target = cursor.bg or normal.fg or 0xffffff
    local function blend(shift)
      local a = bit.band(bit.rshift(bg, shift), 255)
      local b = bit.band(bit.rshift(target, shift), 255)
      return math.floor(a * 0.15 + b * 0.85 + 0.5)
    end
    vim.api.nvim_set_hl(0, "GripRowStripe", { bg = blend(16) * 65536 + blend(8) * 256 + blend(0) })
  end
  stripe_color()
  vim.api.nvim_create_autocmd("ColorScheme", { callback = stripe_color })
  local render = view.render
  view.render = function(buf, state)
    render(buf, state)
    if not vim.api.nvim_buf_is_valid(buf) then return end
    vim.api.nvim_buf_clear_namespace(buf, stripe_ns, 0, -1)
    vim.api.nvim_buf_clear_namespace(buf, column_ns, 0, -1)
    local result = view._sessions[buf] and view._sessions[buf]._render
    if not result or not result.ordered then return end
    for i = 2, #result.ordered, 2 do
      vim.api.nvim_buf_set_extmark(buf, stripe_ns, result.data_start + i - 2, 0, {
        end_row = result.data_start + i - 1,
        end_col = 0,
        hl_group = "GripRowStripe",
        hl_eol = true,
        hl_mode = "combine",
        priority = 10,
      })
    end
    local staged = { GripModified = true, GripInserted = true, GripDeleted = true, GripNullStaged = true }
    local protected = {}
    for _, mark in ipairs(result.marks or {}) do
      if staged[mark.hl] then protected[mark.line .. ":" .. mark.col] = true end
    end
    for row, positions in ipairs(result.byte_positions or {}) do
      for column, name in ipairs(result.visible_columns or {}) do
        local pos = positions[name]
        local line = result.data_start + row - 2
        if pos and not protected[line .. ":" .. pos.start] then
          vim.api.nvim_buf_set_extmark(buf, column_ns, line, pos.start, {
            end_col = pos.finish + 1,
            hl_group = "GripColumnColor" .. ((column - 1) % #palette + 1),
            hl_mode = "combine",
            priority = 110,
          })
        end
      end
    end
  end
  local function setup_sidebar_keymaps()
    local win = schema.get_winid()
    if not win or not vim.api.nvim_win_is_valid(win) then return end
    require("config.sidebar").place(win)
    local buf = vim.api.nvim_win_get_buf(win)
    vim.keymap.set("n", "<Esc>", "<cmd>nohlsearch<cr>",
      { buffer = buf, silent = true, desc = "Arama vurgusunu temizle" })
    require("config.sidebar").setup_buffer(buf)
    vim.keymap.set("n", "q", schema.close,
      { buffer = buf, silent = true, desc = "Şema panelini kapat" })
    for _, key in ipairs({ "n", "N" }) do pcall(vim.keymap.del, "n", key, { buffer = buf }) end
    vim.keymap.set("n", "l", function()
      local url = vim.b[buf].db
      local state = type(url) == "string" and schema.get_state(url) or nil
      local row = vim.api.nvim_win_get_cursor(win)[1]
      local node = state and state.nodes and state.nodes[row - (state.rendered_filter and 4 or 2)]
      if node and node.kind == "table" and not node.is_file and not node.columns_expanded
        and not state.col_cache[node.name] and url:match("^postgres") then
        local key = url .. "\0" .. node.name
        if pending_columns[key] then pending_columns[key].cancelled = true; pending_columns[key] = nil; return end
        local request = { url = url, table_name = node.name,
          plugin_path = vim.fn.fnamemodify(package.searchpath("dadbod-grip.schema", package.path), ":h:h:h") }
        local generation = state._schema_generation
        local token = {}
        pending_columns[key] = token
        local worker = vim.fn.stdpath("config") .. "/lua/config/grip_metadata_worker.lua"
        vim.system({ vim.v.progpath, "--headless", "-u", "NONE", "-l", worker },
          { stdin = vim.json.encode(request), text = true, timeout = 30000 }, function(result)
            vim.schedule(function()
              if pending_columns[key] ~= token or token.cancelled then return end
              pending_columns[key] = nil
              if result.code ~= 0 then
                vim.notify("Grip: sütun bilgileri yüklenemedi", vim.log.levels.WARN)
                return
              end
              local ok, metadata = pcall(vim.json.decode, result.stdout)
              if not ok or type(metadata) ~= "table" or type(metadata.columns) ~= "table" then
                vim.notify("Grip: sütun bilgileri okunamadı", vim.log.levels.WARN)
                return
              end
              if state._schema_generation ~= generation or not vim.api.nvim_buf_is_valid(buf)
                or vim.b[buf].db ~= url then return end
              local pks, fks = {}, {}
              for _, pk in ipairs(metadata.primary_keys or {}) do pks[pk] = true end
              for _, fk in ipairs(metadata.foreign_keys or {}) do fks[fk.column] = fk.ref_table end
              state.col_cache[node.name], state.pk_cache[node.name], state.fk_cache[node.name] = metadata.columns, pks, fks
              state.expanded[node.name] = true
              schema.redraw()
            end)
          end)
        return
      end
      local expanded = node and node.expanded
      if node and node.kind == "table" then expanded = node.columns_expanded end
      local action = expanded and "zc" or "zo"
      local mapping = vim.fn.maparg(action, "n", false, true)
      if mapping.callback then mapping.callback() end
    end, { buffer = buf, silent = true, desc = "Öğeyi aç/kapat" })

  end
  local toggle = schema.toggle
  schema.toggle = function(...)
    local result = toggle(...)
    setup_sidebar_keymaps()
    return result
  end
  local refresh = schema.refresh
  schema.refresh = function(...)
    local result = refresh(...)
    setup_sidebar_keymaps()
    return result
  end
  local setup_keymaps = view._setup_keymaps
  view._setup_keymaps = function(buf)
    setup_keymaps(buf)
    vim.keymap.set("n", "q", M.toggle_workspace,
      { buffer = buf, silent = true, desc = "Grip çalışma alanını gizle" })
    local fk_maps = vim.api.nvim_buf_call(buf, function()
      return { follow = vim.fn.maparg("gf", "n", false, true).callback,
        back = vim.fn.maparg("<C-o>", "n", false, true).callback }
    end)
    if fk_maps.follow then
      for _, key in ipairs({ "<C-ü>", "<C-]>" }) do
        vim.keymap.set("n", key, fk_maps.follow, { buffer = buf, silent = true, desc = "Foreign key satırına git" })
      end
    end
    if fk_maps.back then
      vim.keymap.set("n", "<C-ğ>", fk_maps.back, { buffer = buf, silent = true, desc = "Önceki FK sonucuna dön" })
    end
    local original = vim.api.nvim_buf_call(buf, function()
      return vim.fn.maparg("K", "n", false, true).callback
    end)
    if type(original) ~= "function" then return end
    vim.keymap.set("n", "K", function()
      local session = view._sessions[buf]
      local cell = view.get_cell(buf)
      local grid_win = vim.api.nvim_get_current_win()
      if not session or not cell then return original() end
      local grid_cursor = vim.api.nvim_win_get_cursor(grid_win)
      original()
      local popup_win = vim.api.nvim_get_current_win()
      if popup_win == grid_win then return end
      local popup_buf = vim.api.nvim_get_current_buf()
      local function resize_details()
        local max_width = math.max(1, math.min(vim.o.columns - 4, math.floor(vim.o.columns * 2 / 3) - 2))
        local max_height = math.max(1, math.min(vim.o.lines - vim.o.cmdheight - 4, math.floor(vim.o.lines * 0.85)))
        local longest = 0
        for _, line in ipairs(vim.api.nvim_buf_get_lines(popup_buf, 0, -1, false)) do
          longest = math.max(longest, vim.fn.strdisplaywidth(line))
        end
        local width = math.min(max_width, math.max(30, longest + 2))
        local height = math.min(max_height, vim.api.nvim_buf_line_count(popup_buf))
        vim.api.nvim_win_set_config(popup_win, {
          relative = "editor", width = width, height = height,
          row = math.max(0, math.floor((vim.o.lines - vim.o.cmdheight - height - 2) / 2)),
          col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
        })
      end
      resize_details()
      vim.wo[popup_win].wrap = true
      local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
      local float = vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false })
      -- Terminals may apply opacity to cells matching their default background.
      -- Use a visually identical but distinct color for this float's background.
      local bg = float.bg or normal.bg or (vim.o.background == "light" and 0xffffff or 0x1e1e1e)
      local blue = bit.band(bg, 0xff)
      bg = bg + (blue == 0xff and -1 or 1)
      vim.api.nvim_set_hl(0, "GripRowViewOpaque", { fg = float.fg or normal.fg, bg = bg, blend = 0 })
      vim.wo[popup_win].winblend = 0
      vim.wo[popup_win].winhighlight = table.concat({
        "Normal:GripRowViewOpaque", "NormalNC:GripRowViewOpaque", "NormalFloat:GripRowViewOpaque",
      }, ",")
      -- Grip dismisses its info float on WinLeave, including when its editor opens.
      for _, autocmd in ipairs(vim.api.nvim_get_autocmds({ event = "WinLeave", buffer = popup_buf })) do
        vim.api.nvim_del_autocmd(autocmd.id)
      end
      vim.api.nvim_create_autocmd("WinClosed", {
        pattern = tostring(popup_win), once = true,
        callback = function()
          vim.schedule(function()
            if vim.api.nvim_win_is_valid(grid_win) and vim.api.nvim_win_get_buf(grid_win) == buf then
              vim.api.nvim_set_current_win(grid_win)
              pcall(vim.api.nvim_win_set_cursor, grid_win, grid_cursor)
            end
          end)
        end,
      })
      local columns = session.state.columns
      local max_width = 0
      for _, col in ipairs(columns) do max_width = math.max(max_width, vim.fn.strdisplaywidth(col)) end
      local function color_details()
        vim.api.nvim_buf_clear_namespace(popup_buf, column_ns, 0, -1)
        local lines = vim.api.nvim_buf_get_lines(popup_buf, 0, -1, false)
        local active
        local status = data.row_status(session.state, cell.row_idx)
        for row, line in ipairs(lines) do
          for i, col in ipairs(columns) do
            local prefix = " " .. col .. string.rep(" ", max_width - vim.fn.strdisplaywidth(col)) .. "   "
            if line:sub(1, #prefix) == prefix then active = i; break end
          end
          local col = active and columns[active]
          local changes = session.state.changes[cell.row_idx]
          if col and status ~= "inserted" and status ~= "deleted" and not (changes and changes[col] ~= nil) then
            vim.api.nvim_buf_set_extmark(popup_buf, column_ns, row - 1, 0, {
              end_col = #line, hl_group = "GripColumnColor" .. ((active - 1) % #palette + 1),
              hl_mode = "combine", priority = 110,
            })
          end
        end
      end
      color_details()
      local function detail_stops()
        local stops = {}
        for row, line in ipairs(vim.api.nvim_buf_get_lines(popup_buf, 0, -1, false)) do
          for _, col in ipairs(columns) do
            local prefix = " " .. col .. string.rep(" ", max_width - vim.fn.strdisplaywidth(col)) .. "   "
            if line:sub(1, #prefix) == prefix then
              stops[#stops + 1] = { row, 1 }
              stops[#stops + 1] = { row, math.min(#prefix, math.max(0, #line - 1)) }
              break
            end
          end
        end
        return stops
      end
      local function move_detail(reverse)
        local stops = detail_stops()
        if #stops == 0 then return end
        local cursor = vim.api.nvim_win_get_cursor(popup_win)
        local target
        if reverse then
          for i = #stops, 1, -1 do
            local stop = stops[i]
            if stop[1] < cursor[1] or (stop[1] == cursor[1] and stop[2] < cursor[2]) then target = stop; break end
          end
          target = target or stops[#stops]
        else
          for _, stop in ipairs(stops) do
            if stop[1] > cursor[1] or (stop[1] == cursor[1] and stop[2] > cursor[2]) then target = stop; break end
          end
          target = target or stops[1]
        end
        vim.api.nvim_win_set_cursor(popup_win, target)
      end
      local first = detail_stops()[1]
      if first then vim.api.nvim_win_set_cursor(popup_win, first) end
      vim.keymap.set("n", "<Tab>", function() move_detail(false) end,
        { buffer = popup_buf, silent = true, desc = "Sonraki alan veya değer" })
      vim.keymap.set("n", "<S-Tab>", function() move_detail(true) end,
        { buffer = popup_buf, silent = true, desc = "Önceki alan veya değer" })
      local function edit()
        if view._sessions[buf] ~= session or not vim.api.nvim_win_is_valid(grid_win) then return end
        if not view._is_editable(session) then
          vim.notify("Read-only: no primary key detected", vim.log.levels.INFO)
          return
        end
        local line = vim.api.nvim_win_get_cursor(popup_win)[1]
        local lines = vim.api.nvim_buf_get_lines(popup_buf, 0, line, false)
        local selected
        for i = #lines, 1, -1 do
          for _, col in ipairs(columns) do
            local prefix = " " .. col .. string.rep(" ", max_width - vim.fn.strdisplaywidth(col)) .. "   "
            if lines[i]:sub(1, #prefix) == prefix then selected = col; break end
          end
          if selected then break end
        end
        if not selected then return end
        local render = session._render
        for index, row in ipairs(render.ordered) do
          local pos = render.byte_positions[index] and render.byte_positions[index][selected]
          if row == cell.row_idx and pos then
            vim.api.nvim_win_set_cursor(grid_win, { render.data_start + index - 1, pos.start })
            break
          end
        end
        vim.api.nvim_create_autocmd("BufEnter", {
          buffer = popup_buf, once = true,
          callback = function()
            vim.schedule(function()
              if not vim.api.nvim_buf_is_valid(popup_buf) or not vim.api.nvim_win_is_valid(popup_win) then return end
              local updated = {}
              for _, col in ipairs(columns) do
                local value = data.effective_value(session.state, cell.row_idx, col)
                local prefix = " " .. col .. string.rep(" ", max_width - vim.fn.strdisplaywidth(col)) .. "   "
                local ok, decoded = pcall(vim.fn.json_decode, value or "")
                local json = ok and type(decoded) == "table" and view._json_to_lines(decoded) or nil
                if json and #json > 0 then
                  updated[#updated + 1] = prefix .. json[1]
                  for i = 2, #json do updated[#updated + 1] = string.rep(" ", #prefix) .. json[i] end
                else
                  updated[#updated + 1] = prefix .. (value and value:gsub("\n", "↵"):gsub("\r", "") or "NULL")
                end
              end
              local cursor = vim.api.nvim_win_get_cursor(popup_win)
              vim.bo[popup_buf].modifiable = true
              vim.api.nvim_buf_set_lines(popup_buf, 0, -1, false, updated)
              vim.bo[popup_buf].modifiable = false
              resize_details()
              color_details()
              vim.api.nvim_win_set_cursor(popup_win, { math.min(cursor[1], #updated), 0 })
            end)
          end,
        })
        session.on_edit(buf, {
          row_idx = cell.row_idx, col_name = selected,
          value = data.effective_value(session.state, cell.row_idx, selected),
          storage_type = data.cell_type(session.state, cell.row_idx, selected),
        })
        local editor_win = vim.api.nvim_get_current_win()
        if editor_win ~= popup_win and vim.api.nvim_win_is_valid(popup_win) then
          local config = vim.api.nvim_win_get_config(editor_win)
          if config.relative ~= "" then
            local position = vim.api.nvim_win_get_position(popup_win)
            local row = math.max(0, position[1] + math.floor((vim.api.nvim_win_get_height(popup_win) - config.height) / 2))
            local col = math.max(0, position[2] + math.floor((vim.api.nvim_win_get_width(popup_win) - config.width) / 2))
            vim.api.nvim_win_set_config(editor_win, { relative = "editor", row = row, col = col })
          end
        end
      end
      for _, key in ipairs({ "i", "<CR>" }) do
        vim.keymap.set("n", key, edit, { buffer = popup_buf, silent = true, desc = "Edit row field" })
      end
    end, { buffer = buf, silent = true, desc = "Row view" })
  end
end

return M
