-- Load all colorscheme plugins referenced by Omarchy's theme directories
-- (lazy, never applied here) so they're available for hot-reload / :ThemeMode.
-- New Omarchy theme updates are picked up automatically (just :Lazy sync).

local plugins = {}
local seen = {}

local function add(s)
	if s[1] and s[1] ~= "LazyVim/LazyVim" and not seen[s[1]] then
		seen[s[1]] = true
		table.insert(plugins, {
			s[1],
			name = s.name,
			lazy = true,
			priority = 1000,
		})
	end
end

for _, spec in ipairs(require("config.omarchy-themes").theme_specs()) do
	for _, s in ipairs(spec) do
		add(s)
	end
end
-- Omarchy olmayan makinelerde (Windows, macOS) temalar buradan gelir.
for _, s in ipairs(require("config.theme-plugins-snapshot")) do
	add(s)
end

return plugins
