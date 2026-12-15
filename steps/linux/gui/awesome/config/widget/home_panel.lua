local wibox = require("wibox")
local awful = require("awful")
local beautiful = require("beautiful")
local widget_wrappers = require("widget.wrappers")
local utils = require("utils.utils")
local dpi = require("beautiful.xresources").apply_dpi
local cairo = require("lgi").cairo

----------------------------------------------------------------------------------- Basic class definition
-- Home panel is a window displayed on the home tag of a screen. It contains a grid of tiles, which are added by the
-- caller. Each screen has its own panel.
local HomePanel = {}
HomePanel.__index = HomePanel

function HomePanel.new(args)
    -- Creates an empty home panel. Tiles are added with add_widget_to_grid().
    -- Parameters (fields of args):
    --  screen (screen) - screen to display the panel on
    --  visible_tag (string) - name of the home tag
    local self = setmetatable({}, HomePanel)
    self.screen = args.screen

    -- The home panel is a grid layout. This constant represent the size of one cell in the layout.
    -- All font sizes, margins, spacings, paddings, widget sizes should be some multiple of this value.
    -- It depends on the DPI of the screen, so tiles have to take it from the panel they're created for.
    self.tile_size = dpi(200, self.screen)

    -- Mark the home tag, so it can be distinguished from other tags (see get_home_tag())
    awful.tag.find_by_name(self.screen, args.visible_tag).is_home = true

    -- Some size constants
    self.vertical_placement_percent = 0.2 -- value between 0 (snap to top) and 1 (snap to bottom)
    self.horizontal_placement_percent = 0.5 -- value between 0 (snap to left) and 1 (snap to right)
    self.spacing = self.tile_size * 0.1

    -- Setup the grid layout. Widgets are added later
    self.grid = wibox.layout.grid()
    self.grid.spacing = self.spacing
    self.grid.expand = false
    self.grid.homogeneous = true

    -- Setup a wibox (a window) and embed the grid layout in it. Its size depends on the grid, so it's updated on every change
    self.wibox = wibox {
        width = 1,
        height = 1,
        bg = "#00000000",
        screen = self.screen,
    }
    self.wibox:setup(widget_wrappers.bg(widget_wrappers.margin(self.grid, self.spacing), '#00000000'))
    self:update_geometry()
    self.screen:connect_signal("property::geometry", function() self:update_geometry() end)

    -- Setup visibility of the panel. It should only show itself on one selected tag
    self:refresh_visibility()
    self.screen:connect_signal("tag::history::update", function() self:refresh_visibility() end)

    -- The panel may be visible when its screen is removed. It wouldn't be refreshed anymore, so hide it for good.
    utils.on_screen_removed(self.screen, function() self.wibox.visible = false end)

    self:launch_cava()
    return self
end



----------------------------------------------------------------------------------- Visibility
function HomePanel.get_home_tag(s)
    -- Returns the home tag of a given screen, or of the focused screen if it's nil
    local home_tag_screen = s
    if home_tag_screen == nil then
        home_tag_screen = awful.screen.focused()
    end
    for _, tag in ipairs(home_tag_screen.tags) do
        if tag.is_home then
            return tag
        end
    end
    return nil
end

function HomePanel:is_visible()
    -- Whether the panel is visible, i.e. the home tag of its screen is selected
    local tag = self.screen.selected_tag
    return tag ~= nil and tag.is_home == true
end

function HomePanel:track_visibility(service)
    -- Reports visibility of the home panel to the service, so it doesn't run its command while nobody can see it
    local is_counted_visible = false
    local function set_counted_visible(value)
        if value == is_counted_visible then return end
        is_counted_visible = value
        if value then
            service:inc_visibility()
        else
            service:dec_visibility()
        end
    end
    self.screen:connect_signal("tag::history::update", function()
        set_counted_visible(self:is_visible())
    end)
    utils.on_screen_removed(self.screen, function() set_counted_visible(false) end)
    set_counted_visible(self:is_visible())
end



----------------------------------------------------------------------------------- Methods
function HomePanel:launch_cava()
    -- Launch cava audio visualizer on the bottom of the screen.
    --
    -- The client is recognized by its pid. When it appears, we move it to the home tag of our screen and make it a
    -- borderless, unfocusable, unclickable window stretched along the bottom edge. Its geometry follows later geometry
    -- changes of the screen.
    --
    -- Another nitpick is killing the old client before AwesomeWM restarts. Fortunately there is an 'exit' signal that we can use.
    -- It also has to be killed when the screen is removed, otherwise AwesomeWM would move it to another screen.
    local s = self.screen
    local height_percentage = 0.3
    local cava_pid = awful.spawn('alacritty --option window.opacity=0 --command cava')
    utils.connect_signal_for_screen(s, awesome, "exit", function(reason_restart)
        awful.spawn("kill -9 " .. cava_pid) -- kill the client before restarting
    end)
    utils.on_screen_removed(s, function()
        awful.spawn("kill -9 " .. cava_pid)
    end)

    -- Cava binds to the default output when it starts. Make it reload its config after the output changes, so it
    -- binds to the new one. The pid is of the terminal, so we have to signal its cava child process.
    utils.connect_signal_for_screen(s, awesome, "audioSwitched", function()
        awful.spawn("pkill -USR1 -x cava -P " .. cava_pid)
    end)

    local function update_client_geometry()
        if self.cava_client == nil or not self.cava_client.valid then
            return
        end
        local geometry = s.geometry
        local height = math.floor(geometry.height * height_percentage)
        self.cava_client:geometry {
            x = geometry.x,
            -- Terminals snap their size to a grid of characters and the additional 20 pixels make sure it's really
            -- snapped to bottom.
            y = geometry.y + geometry.height - height + dpi(20, s),
            width = geometry.width,
            height = height,
        }
    end

    local function on_manage(c)
        if c.pid == cava_pid then
            client.disconnect_signal("manage", on_manage) -- there's only one cava client, no need to check other clients
            self.cava_client = c
            c.is_home_panel = true -- custom property, not a part of AwesomeWM. Set first, so moving to home tag is allowed
            c.focusable = false
            c.floating = true
            c.size_hints_honor = false
            c.border_width = 0
            c.shape_input = cairo.ImageSurface(cairo.Format.A1, 0, 0)._native -- empty input shape, mouse goes through the window
            c:move_to_tag(HomePanel.get_home_tag(s)) -- also moves the client to our screen
            update_client_geometry()
        end
    end
    utils.connect_signal_for_screen(s, client, "manage", on_manage)
    s:connect_signal("property::geometry", update_client_geometry)
end



function HomePanel:add_widget_to_grid(widget, col, row, colspan, rowspan)
    if widget.visible then -- disabled services (see DummyService) return hidden widgets, they don't get a tile
        widget = widget_wrappers.margin(widget, self.tile_size * 0.04)
        widget = widget_wrappers.sized_bg(widget, beautiful.color_gray_light, colspan * self.tile_size, rowspan * self.tile_size)
        widget = wibox.widget(widget)
        self.grid:add_widget_at(widget, row, col, rowspan, colspan)
        self:update_geometry()
    end
end

function HomePanel:update_geometry()
    -- Sizes the window to fit the grid and places it on the screen
    local rows, columns = self.grid:get_dimension()
    local grid_width = columns * self.tile_size + (columns - 1) * self.spacing
    local grid_height = rows * self.tile_size + (rows - 1) * self.spacing
    local window_width = math.max(1, grid_width + 2 * self.spacing) -- There are margins
    local window_height = math.max(1, grid_height + 2 * self.spacing) -- There are margins
    local geometry = self.screen.geometry
    self.wibox:geometry {
        width = window_width,
        height = window_height,
        x = geometry.x + (geometry.width - window_width) * self.horizontal_placement_percent,
        y = geometry.y + (geometry.height - window_height) * self.vertical_placement_percent,
    }
end

function HomePanel:refresh_visibility()
    self.wibox.visible = self:is_visible()
end

return HomePanel
