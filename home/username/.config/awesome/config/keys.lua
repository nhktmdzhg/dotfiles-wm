-- Global, client and mouse keybindings.

---@diagnostic disable: undefined-global

local button = require('awful.button')
local dashboard = require('config.dashboard')
local key = require('awful.key')
local mouse = require('awful.mouse')
local previews = require('previews')
local screen = require('awful.screen')
local screenshot = require('awful.screenshot')
local scripts = require('scripts')
local spawn = require('awful.spawn')

local keys = {}

local lockscreen = require('modules.lockscreen')

local hidden_clients = setmetatable({}, { __mode = 'k' })

-- A client the user brings back on its own is no longer ours to restore.
client.connect_signal('property::minimized', function(c)
	if not c.minimized then
		hidden_clients[c] = nil
	end
end)

--- Hides every visible client of the focused tag, or restores the ones this function hid.
local function toggle_show_desktop()
	local tag = screen.focused().selected_tag
	local visible = {}

	for _, c in ipairs(tag:clients()) do
		if c:isvisible() then
			visible[#visible + 1] = c
		end
	end

	if #visible > 0 then
		for _, c in ipairs(visible) do
			previews.capture(c)
			hidden_clients[c] = true
			c.minimized = true
		end

		return
	end

	local restore = {}

	for c in pairs(hidden_clients) do
		restore[#restore + 1] = c
	end

	hidden_clients = {}

	for _, c in ipairs(restore) do
		if c.valid then
			c.minimized = false
		end
	end
end

--- Builds the global, client and mouse keybindings.
-- @param vars table Shared constants from config.vars.
-- @return table Table with globalkeys, clientkeys and clientbuttons.
function keys.init(vars)
	local super = vars.super
	local alt = vars.alt
	local ctrl = vars.ctrl
	local shift = vars.shift
	local home = vars.home
	local margin_top = vars.margin_top
	local margin_bottom = vars.margin_bottom
	local margin_left = vars.margin_left
	local margin_right = vars.margin_right

	local switcher = require('awesome-switcher')

	local function toggle_playback()
		spawn({ 'playerctl', 'play-pause' })
	end

	local globalkeys = { -- Brightness controls --
		key({}, 'XF86MonBrightnessUp', function()
			scripts.change_brightness(1)
		end),
		key({}, 'XF86MonBrightnessDown', function()
			scripts.change_brightness(-1)
		end), -- Audio-volume controls --
		key({}, 'XF86AudioRaiseVolume', function()
			scripts.set_volume('up')
		end),
		key({}, 'XF86AudioLowerVolume', function()
			scripts.set_volume('down')
		end),
		key({}, 'XF86AudioMute', function()
			scripts.set_volume('toggle')
		end),
		key({}, 'XF86AudioPlay', toggle_playback),
		key({}, 'XF86AudioNext', function()
			spawn({ 'playerctl', 'next' })
		end),
		key({}, 'XF86AudioPrev', function()
			spawn({ 'playerctl', 'previous' })
		end),
		key({}, 'XF86AudioStop', toggle_playback),
		key({}, 'XF86AudioPause', toggle_playback), -- Window controls --
		key({ alt }, 'Tab', function()
			switcher.switch(1, alt, 'Alt_L', shift, 'Tab')
		end),
		key({ alt, shift }, 'Tab', function()
			switcher.switch(-1, alt, 'Alt_L', shift, 'Tab')
		end), -- Menu controls --
		key({ super }, 'Escape', function()
			dashboard.toggle()
		end),
		key({ alt }, 'F2', function()
			spawn({ 'rofi', '-no-lazy-grab', '-show', 'drun' })
		end), -- Screenshot controls --
		key({}, 'Print', function()
			spawn({ 'shutter' })
		end),
		key({ ctrl }, 'Print', function()
			local ss = screenshot({
				interactive = true,
				directory = '/tmp',
			})
			-- Copy the saved screenshot to the clipboard and delete the file.
			ss:connect_signal('file::saved', function(_, file_path)
				spawn.with_shell('xclip -selection clipboard -t image/png -i ' .. file_path .. ' && rm ' .. file_path)
			end)

			ss:refresh()
		end), -- Applications --
		key({ super }, 'e', function()
			spawn({ 'wezterm-gui', '-e', 'yazi' })
		end),
		key({ super }, 'l', function()
			lockscreen.show()
		end),
		key({ ctrl, alt }, 't', function()
			spawn({ 'wezterm-gui' })
		end),
		key({ ctrl, shift }, 'Escape', function()
			spawn({ 'wezterm-gui', '-e', 'btm' })
		end), -- Awesome --
		key({ super, ctrl }, 'r', awesome.restart),
		key({ super }, 'd', toggle_show_desktop),
		key({ super }, 'b', function()
			spawn({ 'env', 'LD_PRELOAD=/usr/lib/liblotus-apphook.so', 'firefox' })
		end),
		key({ super }, 'n', function()
			spawn({ 'wezterm-gui', '-e', 'helix' })
		end),
		key({ super }, 'c', function()
			spawn({ 'equicord' })
		end),
		-- Naughty toggle --
		key({ super, ctrl }, 'n', function()
			require('config.notifications').toggle_naughty()
		end),
	}

	local clientkeys = {
		key({ super, shift }, 'Up', function(c)
			c:relative_move(0, -10, 0, 0)
		end),
		key({ super, shift }, 'Down', function(c)
			c:relative_move(0, 10, 0, 0)
		end),
		key({ super, shift }, 'Left', function(c)
			c:relative_move(-10, 0, 0, 0)
		end),
		key({ super, shift }, 'Right', function(c)
			c:relative_move(10, 0, 0, 0)
		end),
		key({ super }, 'Up', function(c)
			local wa = c.screen.workarea
			c:geometry({
				x = wa.x + margin_left,
				y = wa.y + margin_top,
				width = wa.width - margin_left - margin_right,
				height = (wa.height - margin_top - margin_bottom) / 2,
			})
		end),
		key({ super }, 'Down', function(c)
			local wa = c.screen.workarea
			local height = (wa.height - margin_top - margin_bottom) / 2
			c:geometry({
				x = wa.x + margin_left,
				y = wa.y + margin_top + height,
				width = wa.width - margin_left - margin_right,
				height = height,
			})
		end),
		key({ super }, 'Left', function(c)
			local wa = c.screen.workarea
			c:geometry({
				x = wa.x + margin_left,
				y = wa.y + margin_top,
				width = (wa.width - margin_left - margin_right) / 2,
				height = wa.height - margin_top - margin_bottom,
			})
		end),
		key({ super }, 'Right', function(c)
			local wa = c.screen.workarea
			local width = (wa.width - margin_left - margin_right) / 2
			c:geometry({
				x = wa.x + margin_left + width,
				y = wa.y + margin_top,
				width = width,
				height = wa.height - margin_top - margin_bottom,
			})
		end), -- Window controls --
		key({ alt }, 'F4', function(c)
			c:kill()
		end),
		key({ super }, 'f', function(c)
			c.fullscreen = not c.fullscreen
			c:raise()
		end),
		key({ super }, 'x', function(c)
			c.maximized = not c.maximized
			c:raise()
		end),
		key({ super }, 'z', function(c)
			previews.capture(c)
			c.minimized = true
		end),
	}

	local clientbuttons = {
		button({}, 1, function(c)
			c:emit_signal('request::activate', 'mouse_click', {
				raise = true,
			})
		end),
		button({ super }, 1, function(c)
			c:emit_signal('request::activate', 'mouse_click', {
				raise = true,
			})
			mouse.client.move(c)
		end),
		button({ super }, 3, function(c)
			c:emit_signal('request::activate', 'mouse_click', {
				raise = true,
			})
			mouse.client.resize(c)
		end),
	}

	return {
		globalkeys = globalkeys,
		clientkeys = clientkeys,
		clientbuttons = clientbuttons,
	}
end

return keys
