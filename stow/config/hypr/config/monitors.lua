-- Tower's fixed two-monitor layout: AORUS main, ASUS portrait on the left.
local M = {}

M.main = "DP-3"
M.aux = "DP-2"

hl.monitor({
	output = M.main,
	mode = "2560x1440@165",
	position = "1152x608",
	scale = 1,
	transform = 0,
})

hl.monitor({
	output = M.aux,
	mode = "2560x1440",
	position = "0x0",
	scale = 1.25,
	transform = 3,
})

return M
