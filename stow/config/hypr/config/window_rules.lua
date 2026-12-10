local vars = require("config.vars")

-- A plain rule opacity multiplies active_opacity and inactive_opacity; "override"
-- replaces them, so these windows are fully opaque whether focused or not.
local OPAQUE = "1 override 1 override"

hl.window_rule({
	name = "noctalia-settings",
	match = { class = "^dev\\.noctalia\\.Noctalia$" },
	float = true,
	size = { 1080, 920 },
})

hl.layer_rule({
	name = "noctalia",
	match = {
		namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$",
	},
	no_anim = true,
	ignore_alpha = 0.5,
	blur = true,
	blur_popups = true,
})

hl.window_rule({
	name = "dux-windows",
	match = { class = "^dev\\.duxlabs\\.shell$" },
	float = true,
	size = { 1080, 920 },
})

hl.layer_rule({
	name = "dux",
	match = {
		namespace = "^dms:(bar|notification-popup|dock|popout|control-center|osd|toast|spotlight|launcher|power-menu|clipboard-popout|dash)$",
	},
	no_anim = true,
	ignore_alpha = 0.5,
	blur = true,
	blur_popups = true,
})

local suppressMaximizeRule = hl.window_rule({
	-- Ignore maximize requests from all apps. You'll probably like this.
	name = "suppress-maximize-events",
	match = { class = ".*" },

	suppress_event = "maximize",
})

---@param window HL.Window
hl.on("window.open", function(window)
	if window.title == "Picture-in-Picture" then
		hl.dispatch(hl.dsp.window.resize({ window = window, y = -180, x = 0, relative = true }))
		local windows = window.workspace:get_windows()
		for _, w in ipairs(windows) do
			---@cast w HL.Window
			if w.title ~= window.title then
				hl.dispatch(hl.dsp.focus({ window = w }))
				hl.dispatch(hl.dsp.layout("fit expand"))
			end
		end
	end
end)

local function apply_tag(tag, rules)
	for _, rule in ipairs(rules) do
		hl.window_rule({
			match = rule,
			tag = "+" .. tag,
		})
	end
end

local function tagged_rule(name, opts)
	opts.name = name
	opts.match = { tag = name .. "*" }

	hl.window_rule(opts)
end

-- Browser
apply_tag("browser", {
	{ class = "^([Ff]irefox|org.mozilla.firefox|[Ff]irefox-esr|[Ff]irefox-bin)$" },
	{ class = "^([Gg]oogle-chrome(-beta|-dev|-unstable)?)$" },
	{ class = "^(chrome-.+-Default)$" },
	{ class = "^([Mm]icrosoft-edge(-stable|-beta|-dev|-unstable))$" },
	{ class = "^(Brave-browser(-beta|-dev|-unstable)?)$" },
	{ class = "^([Tt]horium-browser|[Cc]achy-browser)$" },
	{ class = "^(zen-alpha|zen)$" },
})

-- Notifications
apply_tag("notif", {
	{ class = "^(swaync-control-center|swaync-notification-window|swaync-client|class)$" },
})

-- Music
apply_tag("music", {
	{ class = "^(Spotify)$" },
	{ class = "^(com.github.th-ch.youtube-music)$" },
})

tagged_rule("music", {
	workspace = "3 silent",
	opacity = OPAQUE,
})

hl.window_rule({
	name = "youtube-music-workspace",
	match = { class = "^(com.github.th-ch.youtube-music)$" },
	workspace = "3 silent",
})

-- Terminals
apply_tag("terminal", {
	{
		class = "^(com.mitchellh.ghostty|Alacritty|kitty|kitty-dropterm|org.wezfurlong.wezterm|tmux)$",
	},
})

-- Email
apply_tag("email", {
	{ class = "^([Tt]hunderbird|org.gnome.Evolution)$" },
	{ class = "^(eu.betterbird.Betterbird)$" },
})

-- Projects
apply_tag("projects", {
	{ class = "^(codium|codium-url-handler|VSCodium)$" },
	{ class = "^(VSCode|code-url-handler)$" },
	{ class = "^(jetbrains-.+)$" },
})

-- Screenshare
apply_tag("screenshare", {
	{ class = "^(com.obsproject.Studio)$" },
})

-- Instant Messaging
apply_tag("im", {
	{ class = "^([Dd]iscord|[Ww]ebCord|[Vv]esktop)$" },
	{ class = "^([Ff]erdium)$" },
	{ initial_title = "^(web\\.whatsapp\\.com.*)$" },
	{ class = "^([Ww]hatsapp-for-linux)$" },
	{ class = "^(ZapZap|com.rtosta.zapzap)$" },
	{ class = "^(org.telegram.desktop|io.github.tdesktop_x64.TDesktop)$" },
	{ class = "^(teams-for-linux)$" },
})

tagged_rule("im", {
	workspace = "3 silent",
	opacity = OPAQUE,
})

-- AI
apply_tag("ai", {
	{ initial_title = "(.*[Cc]hat[Gg][Pp][Tt].*)" },
})

tagged_rule("ai", {
	workspace = "6 silent",
})

-- Games
apply_tag("games", {
	{ class = "^(gamescope)$" },
	{ class = "^(steam_app_\\d+)$" },
	{ class = "^(Terraria.bin.x86_64)$" },
	{ initial_title = "^(Godot)$" },
})

tagged_rule("games", {
	workspace = "8",
	no_blur = true,
	fullscreen = true,
	fullscreen_state = "3 3",
	opacity = OPAQUE,
	monitor = vars.monitor_main,
})

-- Game Stores
apply_tag("gamestore", {
	{ class = "^([Ss]team)$" },
	{ title = "^([Ll]utris)$" },
	{ class = "^(com.heroicgameslauncher.hgl)$" },
})

tagged_rule("gamestore", {
	workspace = "5 silent",
})

-- File Managers
apply_tag("file-manager", {
	{ class = "^([Tt]hunar|org.gnome.Nautilus|[Pp]cmanfm-qt)$" },
	{ class = "^(app.drey.Warp)$" },
})

tagged_rule("file-manager", {
	opacity = OPAQUE,
})

-- Wallpaper
apply_tag("wallpaper", {
	{ class = "^([Ww]aytrogen)$" },
})

tagged_rule("wallpaper", {
	float = true,
	size = { "monitor_w*0.7", "monitor_h*0.7" },
})

-- Multimedia
apply_tag("multimedia", {
	{ class = "^([Aa]udacious)$" },
})

apply_tag("multimedia_video", {
	{ class = "^([Mm]pv|vlc)$" },
})

tagged_rule("multimedia_video", {
	no_blur = true,
	opacity = OPAQUE,
})

-- Settings
apply_tag("settings", {
	{ title = "^(ROG Control)$" },
	{ class = "^(wihotspot(-gui)?)$" },
	{ class = "^([Bb]aobab|org.gnome.[Bb]aobab)$" },
	{ class = "^(gnome-disks)$" },
	{ title = "(Kvantum Manager)" },
	{ class = "^(file-roller|org.gnome.FileRoller)$" },
	{ class = "^(nm-applet|nm-connection-editor|blueman-manager)$" },
	{ class = "^(pavucontrol|org.pulseaudio.pavucontrol|com.saivert.pwvucontrol)$" },
	{ class = "^(qt5ct|qt6ct|[Yy]ad)$" },
	{ class = "(xdg-desktop-portal-gtk)" },
	{ class = "^(org.kde.polkit-kde-authentication-agent-1)$" },
	{ class = "^([Rr]ofi)$" },
})

tagged_rule("settings", {
	float = true,
	size = { "monitor_w*0.7", "monitor_h*0.7" },
})

-- Viewers
apply_tag("viewer", {
	{
		class = "^(gnome-system-monitor|org.gnome.SystemMonitor|io.missioncenter.MissionCenter)$",
	},
	{ class = "^(evince)$" },
	{ class = "^(eog|org.gnome.Loupe)$" },
})

tagged_rule("viewer", {
	float = true,
})

-- Floating Windows
apply_tag("floating-window", {
	{
		class = "(blueberry.py|Impala|Wiremix|org.gnome.NautilusPreviewer|com.gabm.satty|Omarchy|About|TUI.float)",
	},
	{
		class = "(xdg-desktop-portal-gtk|sublime_text|DesktopEditors)",
		title = "^(Open.*Files?|Save.*Files?|Save.*As|All Files|Save)",
	},
})

tagged_rule("floating-window", {
	float = true,
	center = true,
	opacity = OPAQUE,
	size = { "monitor_w*0.8", "monitor_h*0.8" },
})

apply_tag("pop-up", {
	{
		title = "^(Rename) .*$",
		class = "^thunar$",
	},
	{ class = "^(qalculate-gtk)$" },
})

tagged_rule("pop-up", {
	float = true,
	opacity = OPAQUE,
	size = { 400, 140 },
	move = { "(cursor_x-(window_w*0.5))", "(cursor_y-(window_h*0.5))" },
	-- focus = true,
})

-- Fullscreen idle inhibit
hl.window_rule({
	name = "idle-inhibit-fullscreen",
	match = { fullscreen = true },
	idle_inhibit = "fullscreen",
})

-- Picture in Picture
hl.window_rule({
	name = "picture-in-picture",
	match = { title = "^(Picture-in-Picture)$" },
	opacity = OPAQUE,
	pin = true,
})
