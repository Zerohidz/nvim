local request = vim.json.decode(io.read("*a"))
vim.opt.runtimepath:append(request.plugin_path)
require("config.grip_postgres_fk").setup()
local db = require("dadbod-grip.db")
local cols, err = db.get_column_info(request.table_name, request.url)
if not cols then error(err or "column metadata unavailable") end
local pks, pk_err = db.get_primary_keys(request.table_name, request.url)
if pk_err then error(pk_err) end
local fks, fk_err = db.get_foreign_keys(request.table_name, request.url)
if fk_err then error(fk_err) end
io.write(vim.json.encode({ columns = cols, primary_keys = pks, foreign_keys = fks }))
