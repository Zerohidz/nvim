local M = {}

function M.setup()
  local secrets = require("dadbod-grip.secrets")
  local expand = secrets.expand
  local helper = vim.fn.expand("~/.local/libexec/grip-keychain")
  local reference = "%${GRIP_KEYCHAIN_([A-Z0-9_]+)}"

  -- Grip already masks userinfo passwords. Also mask libpq's query parameter.
  local sql = require("dadbod-grip.sql")
  local redact_url = sql.redact_url
  sql.redact_url = function(url)
    return (redact_url(url):gsub("([?&]password=)[^&#]*", "%1***"))
  end

  secrets.expand = function(url, entry)
    local first, last, account = url:find(reference)
    if not first then
      return expand(url, entry)
    end

    local prefix, prefix_error = expand(url:sub(1, first - 1), entry)
    if not prefix then
      return nil, prefix_error
    end
    local suffix, suffix_error = expand(url:sub(last + 1), entry)
    if not suffix then
      return nil, suffix_error
    end

    if vim.fn.executable(helper) ~= 1 then
      return nil, "Grip Keychain helper is unavailable"
    end
    local result = vim.system({ helper, "read", account }):wait(15000)
    if result.code ~= 0 or not result.stdout or result.stdout == "" then
      return nil, "Grip could not read Keychain item " .. account
    end
    return prefix .. result.stdout .. suffix
  end
end

return M
