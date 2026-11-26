local M = {}

local monitors = require("config.monitors")

M.monitor_main = monitors.main
M.monitor_aux = monitors.aux

M.terminal = "ghostty"
M.mod = "SUPER"
M.mainMod = M.mod
M.scriptsDir = "$HOME/.config/bin"

M.terminal = "ghostty"
M.browser = "firefox"

return M
