local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local markup_utils = require("utils.markup")
local widget_wrappers = require("widget.wrappers")
local get_shutdown_service = require("services.shutdown")
local rules_utils = require("utils.rules")

local services_utils = require("services.common.utils")
local get_multimedia_sync_service = require("services.multimedia_sync")
local get_spieven_service = require("services.spieven")
local get_rpi_led_service = require("services.rpi_led")
local get_repos_service = require("services.repos")
local get_system_usage_service = require("services.system_usage")
local get_disk_usage_service = require("services.disk_usage")

----------------------------------------------------------------------------------- Global utils
local tile_size = services_utils.tile_size



----------------------------------------------------------------------------------- Tile widgets
local function create_greeting_tile(user)
    local icon = wibox.widget.imagebox(beautiful.arch_logo, true, gears.shape.rect)
    icon.forced_height = tile_size * 0.9
    icon.forced_width = tile_size * 0.9
    icon = widget_wrappers.horizontal_margin(icon, tile_size * 0.08)
    icon = wibox.widget(icon)

    local greeting = wibox.widget.textbox('Hello, ' .. user .. '!')
    greeting.align = 'center'
    greeting.font = "sans " .. tostring(tile_size * 0.12)

    local shutdown_button = wibox.widget.textbox()
    shutdown_button.align = 'center'
    shutdown_button.font = "sans " .. tostring(tile_size * 0.15)
    shutdown_button.markup = markup_utils.wrap_span('', beautiful.color_theme, nil)
    shutdown_button:connect_signal("button::press", function (self, lx, ly, button, mods, metadata)
        if button == 1 then
            get_shutdown_service():toggle_popup()
        end
    end)

    local widget = wibox.layout.fixed.vertical(icon, greeting, shutdown_button)
    widget.spacing = tile_size * 0.2
    return widget
end

----------------------------------------------------------------------------------- Main

return function(visible_tag, user, screen)
    -- Main function composing the panel from above widgets

    -- Some size constants
    local vertical_placement_percent = 0.2 -- value between 0 (snap to top) and 1 (snap to bottom)
    local horizontal_placement_percent = 0.5 -- value between 0 (snap to left) and 1 (snap to right)
    local spacing = tile_size * 0.1

    -- Setup the grid layout with widgets
    local root_layout = wibox.layout.grid()
    root_layout.spacing = spacing
    root_layout.expand = false
    root_layout.homogeneous = true
    local function add_widget_to_grid(widget, col, row, colspan, rowspan)
        if not widget.visible then
            return -- disabled services (see DummyService) return hidden widgets, they don't get a tile
        end
        local widget = widget_wrappers.margin(widget, tile_size * 0.04)
        widget = widget_wrappers.sized_bg(widget, beautiful.color_gray_light, colspan * tile_size, rowspan * tile_size)
        widget = wibox.widget(widget)
        root_layout:add_widget_at(widget, row, col, rowspan, colspan)
    end
    add_widget_to_grid(create_greeting_tile(user),                                     1, 1,   1, 2)
    add_widget_to_grid(get_rpi_led_service():create_home_panel_widget(screen),         1, 3,   1, 1)
    add_widget_to_grid(get_repos_service():create_home_panel_widget(screen),           2, 1,   4, 3)
    add_widget_to_grid(get_system_usage_service():create_home_panel_widget(screen),    6, 1,   3, 3)
    add_widget_to_grid(get_multimedia_sync_service():create_home_panel_widget(screen), 1, 4,   2, 1)
    add_widget_to_grid(get_spieven_service():create_home_panel_widget(screen),         3, 4,   2, 1)
    add_widget_to_grid(get_disk_usage_service():create_home_panel_widget(screen),      5, 4,   4, 1)

    -- Setup a wibox (a window) and embed the grid layout in it
    local rows, columns = root_layout:get_dimension()
    local grid_width = columns * tile_size + (columns - 1) * spacing
    local grid_height = rows * tile_size + (rows - 1) * spacing
    local window_width = grid_width + 2 * spacing -- There are margins
    local window_height = grid_height + 2 * spacing -- There are margins
    local widget = wibox {
        width = window_width,
        height = window_height,
        x = (screen.geometry.width - window_width) * horizontal_placement_percent,
        y = (screen.geometry.height - window_height) * vertical_placement_percent,
        bg = "#00000000",
        screen = screen,
    }
    widget:setup(widget_wrappers.bg(widget_wrappers.margin(root_layout, spacing), '#00000000'))

    -- Setup visibility of the panel. It should only show itself on one selected tag
    widget.refresh_visibility = function(self)
        self.visible = services_utils.is_home_panel_visible(screen)
    end
    widget:refresh_visibility()
    screen:connect_signal("tag::history::update", function() widget:refresh_visibility() end)

    -- Launch cava audio visualizer on the bottom of the screen.
    --
    -- We need to define an awful.rule to set some properties to make it look good. Because this rule depend on screen resolution, it
    -- will have to be different for each screen. Hence, we generate a separate client class for each screen, so they are distinguishable.
    --
    -- Another nitpick is killing the old client before AwesomeWM restarts. Fortunately there is an 'exit' signal that we can use.
    local client_class = "HOME_CAVA" .. screen.index
    local cava_pid = awful.spawn('alacritty --class ' .. client_class .. ' --option window.opacity=0 --command cava')
    awesome.connect_signal('exit', function(reason_restart)
        awful.spawn("kill -9 " .. cava_pid) -- kill the client before restarting
    end)
    awful.rules.rules = gears.table.join(
        awful.rules.rules,
        {
            rules_utils.get_home_panel_cava_rule(visible_tag, client_class, screen.geometry.width, screen.geometry.height, 0.3)
        }
    )
end
