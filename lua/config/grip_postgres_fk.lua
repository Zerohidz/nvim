local M = {}

function M.setup()
  local pg = require('dadbod-grip.adapters.postgresql')
  local sql = require('dadbod-grip.sql')
  pg.get_foreign_keys = function(table_name, url)
    local schema, table_part = sql.split_table_name(table_name, 'public')
    local query = string.format([[
      SELECT source_column.attname, target_schema.nspname, target_table.relname, target_column.attname
      FROM pg_catalog.pg_constraint constraint_row
      JOIN pg_catalog.pg_class source_table ON source_table.oid = constraint_row.conrelid
      JOIN pg_catalog.pg_namespace source_schema ON source_schema.oid = source_table.relnamespace
      JOIN pg_catalog.pg_class target_table ON target_table.oid = constraint_row.confrelid
      JOIN pg_catalog.pg_namespace target_schema ON target_schema.oid = target_table.relnamespace
      CROSS JOIN LATERAL unnest(constraint_row.conkey, constraint_row.confkey)
        WITH ORDINALITY AS key_pair(source_key, target_key, position)
      JOIN pg_catalog.pg_attribute source_column ON source_column.attrelid = source_table.oid AND source_column.attnum = key_pair.source_key
      JOIN pg_catalog.pg_attribute target_column ON target_column.attrelid = target_table.oid AND target_column.attnum = key_pair.target_key
      WHERE constraint_row.contype = 'f' AND source_schema.nspname = %s AND source_table.relname = %s
      ORDER BY constraint_row.oid, key_pair.position
    ]], sql.quote_value(schema), sql.quote_value(table_part))
    local result, err = pg.query(query, url)
    if not result then return {}, err end
    local fks = {}
    for _, row in ipairs(result.rows) do
      fks[#fks + 1] = { column = row[1], ref_table = row[2] .. '.' .. row[3], ref_column = row[4] }
    end
    return fks
  end
end
return M
