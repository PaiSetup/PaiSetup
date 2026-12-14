local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local widget_wrappers = require("widget.wrappers")
local rules_utils = require("utils.rules")
local dpi = require("beautiful.xresources").apply_dpi

----------------------------------------------------------------------------------- Basic class definition
-- Home panel is a window displayed on the home tag of a screen. It contains a grid of tiles, which are added by the
-- caller. Each screen has its own panel.
local HomePanel = {}
HomePanel.__index = HomePanel

function HomePanel.new(args)
    -- Creates an empty home panel. Tiles are added with add_widget_to_grid().
    -- Parameters (fields of args):
    --  screen (screen) - screen to display the panel on
    --  visible_tag (string) - name of the home tag, used for the cava client rule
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

    self:launch_cava(args.visible_tag)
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
    local panel_screen = self.screen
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
    panel_screen:connect_signal("tag::history::update", function()
        set_counted_visible(self:is_visible())
    end)
    screen.connect_signal("removed", function(s)
        if s == panel_screen then
            set_counted_visible(false)
        end
    end)
    set_counted_visible(self:is_visible())
end



----------------------------------------------------------------------------------- Methods
function HomePanel:launch_cava(visible_tag)
    -- Launch cava audio visualizer on the bottom of the screen.
    --
    -- We need to define an awful.rule to set some properties to make it look good. Because this rule depend on screen resolution, it
    -- will have to be different for each screen. Hence, we generate a separate client class for each screen, so they are distinguishable.
    --
    -- Another nitpick is killing the old client before AwesomeWM restarts. Fortunately there is an 'exit' signal that we can use.
    local s = self.screen
    local client_class = "HOME_CAVA" .. s.index
    local cava_pid = awful.spawn('alacritty --class ' .. client_class .. ' --option window.opacity=0 --command cava')
    awesome.connect_signal('exit', function(reason_restart)
        awful.spawn("kill -9 " .. cava_pid) -- kill the client before restarting
    end)
    awful.rules.rules = gears.table.join(
        awful.rules.rules,
        {
            rules_utils.get_home_panel_cava_rule(visible_tag, client_class, s.geometry.width, s.geometry.height, 0.3)
        }
    )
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
