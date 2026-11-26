local vars = require("config.vars")

local UTILITIES = {
	-- "dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP=Hyprland",
	-- "systemctl --user import-environment DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP",
	-- "nm-applet --indicator",
	-- "mako",
	-- "ags",
	-- "blueman-applet",
	-- "hyprsunset",
	-- "walker --gapplication-service",
	"thunar --daemon",
	-- "elephant",
	-- "openrgb -p Default",
	-- "fcitx5",
}

local MAIN_APPS = {
	{
		name = "startup-ghostty",
		match = { class = "^(com\\.mitchellh\\.ghostty)$" },
		workspace = "1",
		monitor = vars.monitor_main,
		command = vars.terminal,
		silent = false,
	},
	{ command = vars.browser, workspace = "2", monitor = vars.monitor_aux },
}

local ROUTED_APPS = {
	{
		name = "startup-steam",
		match = { class = "^(steam)$" },
		workspace = "5",
		monitor = vars.monitor_main,
		command = "setpriv --ambient-caps -all steam",
	},
	{
		name = "startup-youtube-music",
		match = { class = "^(com.github.th-ch.youtube-music)$" },
		workspace = "3",
		monitor = vars.monitor_aux,
		command = "pear-desktop",
	},
	{
		name = "startup-whatsapp",
		match = { initial_title = "^(web\\.whatsapp\\.com.*)$" },
		workspace = "3",
		monitor = vars.monitor_aux,
		command = "chromium --app=https://web.whatsapp.com",
	},
	{
		name = "startup-ai",
		-- match   = { initial_title = "^(claude.ai_/)$" },
		match = { title = "^(ChatGPT)$" },
		workspace = "6",
		monitor = vars.monitor_aux,
		-- command = "chromium --app=https://claude.ai",
		command = "chromium --app=https://chatgpt.com",
		delay = 1500,
	},
}

-- ─── logic ───────────────────────────────────────────────────────────────────

local RULE_TIMEOUT = 30000

local function launch_routed(app)
	local workspace = app.workspace .. (app.silent == false and "" or " silent")
	local rule = hl.window_rule({
		name = app.name,
		match = app.match,
		workspace = workspace,
		monitor = app.monitor,
	})
	hl.exec_cmd(app.command, {
		workspace = workspace,
		monitor = app.monitor,
	})
	hl.timer(function()
		rule:set_enabled(false)
	end, { timeout = RULE_TIMEOUT, type = "oneshot" })
end

-- ─── startup ─────────────────────────────────────────────────────────────────

hl.on("hyprland.start", function()
	for _, cmd in ipairs(UTILITIES) do
		hl.exec_cmd(cmd)
	end

	for _, app in ipairs(MAIN_APPS) do
		if app.match then
			launch_routed(app)
		else
			hl.exec_cmd(app.command, { workspace = app.workspace, monitor = app.monitor })
		end
	end
	for _, app in ipairs(ROUTED_APPS) do
		if app.delay then
			hl.timer(function()
				launch_routed(app)
			end, { timeout = app.delay, type = "oneshot" })
		else
			launch_routed(app)
		end
	end
end)
