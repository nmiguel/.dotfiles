local vars = require("config.vars")

hl.config({ cursor = { default_monitor = vars.monitor_main } })

hl.config({ dwindle = {
	smart_split = false,
} })

hl.config({
	ecosystem = {
		no_update_news = true,
		no_donation_nag = true,
	},
})

hl.config({
	misc = {
		initial_workspace_tracking = 0,
		disable_splash_rendering = true,
		disable_hyprland_logo = true,
	},
})

hl.config({
	scrolling = {
		explicit_column_widths = "0.5,0.985",
		follow_min_visible = 1.0,
		-- focus_fit_method = 0,
	},
})

hl.workspace_rule({ workspace = string.format("m[%s]", vars.monitor_aux), layout_opts = { direction = "up" } })

for _, workspace in ipairs({ 1, 4, 5 }) do
	hl.workspace_rule({ workspace = tostring(workspace), monitor = vars.monitor_main })
end

for _, workspace in ipairs({ 2, 3, 6 }) do
	hl.workspace_rule({ workspace = tostring(workspace), monitor = vars.monitor_aux })
end

-- cursor {
--     no_warps = true,
--     warp_on_change_workspace = 0,
-- }
