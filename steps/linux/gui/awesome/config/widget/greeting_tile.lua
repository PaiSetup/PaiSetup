local wibox = require("wibox")
local gears = require("gears")
local beautiful = require("beautiful")
local markup_utils = require("utils.markup")
local widget_wrappers = require("widget.wrappers")
local get_shutdown_service = require("services.shutdown")

-- Home panel tile with a logo, greeting for the user and a button opening the shutdown popup
return function(home_panel, user)
    local icon = wibox.widget.imagebox(beautiful.arch_logo, true, gears.shape.rect)
    icon.forced_height = home_panel.tile_size * 0.9
    icon.forced_width = home_panel.tile_size * 0.9
    icon = widget_wrappers.horizontal_margin(icon, home_panel.tile_size * 0.08)
    icon = wibox.widget(icon)

    local greeting = wibox.widget.textbox('Hello, ' .. user .. '!')
    greeting.align = 'center'
    greeting.font = "sans " .. tostring(home_panel.tile_size * 0.12)

    local shutdown_button = wibox.widget.textbox()
    shutdown_button.align = 'center'
    shutdown_button.font = "sans " .. tostring(home_panel.tile_size * 0.15)
    shutdown_button.markup = markup_utils.wrap_span('', beautiful.color_theme, nil)
    shutdown_button:connect_signal("button::press", function (self, lx, ly, button, mods, metadata)
        if button == 1 then
            get_shutdown_service():toggle_popup()
        end
    end)

    local widget = wibox.layout.fixed.vertical(icon, greeting, shutdown_button)
    widget.spacing = home_panel.tile_size * 0.2
    return widget
end
