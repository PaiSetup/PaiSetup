local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local dpi = require("beautiful.xresources").apply_dpi
local Service = require("services.common.service")
local services_utils = require("services.common.utils")
local utils = require("utils.utils")

----------------------------------------------------------------------------------- Basic class definition
-- Gives access to the system tray, displayed in a popup below the statusbar. There's nothing to query, so the command
-- is a dummy. X11 allows only one system tray, so the popup and its statusbar widget are shown only on the primary
-- screen. The primary screen changes when it's disconnected, so each screen has a widget, hidden unless it's primary.
local TrayService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function TrayService.new()
    local self = Service.new {
        class = TrayService,
        friendly_name = "Tray",
        command = function() return "" end,
        interval = 3600,
    }
    self.statusbar_widgets = {} -- statusbar widgets keyed by their screens
    self.is_open = false -- target state of the popup, it may still be animating towards it
    self:create_popup()
    return self
end



----------------------------------------------------------------------------------- Popup
function TrayService:create_popup()
    local margins = {
        top = beautiful.wibar_height + 2 * beautiful.wibar_border_width,
        right = beautiful.wibar_border_width,
    }
    local width = dpi(40)
    local height = width * 4 -- I cannot make this change height based on the number of apps, so we just hardcode space for 4 apps :()

    local systray = wibox.widget.systray()
    systray.forced_width = width
    systray.forced_height = height
    systray:set_horizontal(false)

    self.popup = awful.popup {
        widget    = systray,
        ontop     = true,
        screen    = screen.primary,
        placement = function(c) return awful.placement.top_right(c, { margins = margins }) end,
        shape     = gears.shape.rounded_rect,
        visible   = false,
        minimum_width = width,
        maximum_width = width,
        minimum_height = 1, -- animated, see set_popup_height()
        maximum_height = 1,
        hide_on_right_click = false,
    }
    utils.move_off_removed_screens(self.popup)
    self.popup:connect_signal("button::press", function(_, _, _, button)
        if button == 1 or button == 3 then
            self:toggle_popup()
        end
    end)

    -- Opening and closing is animated by scaling the popup's height. The systray keeps its size, so the part below
    -- the popup's current height is simply cut off. Popups cannot have 0 height, so 1 is the closed state.
    self.popup_full_height = height
    self.popup_height = 1
    self.animation_progress = 0 -- from 0 to 1
    self.animation_start_height = 1
    self.animation_timer = gears.timer {
        timeout = 1 / 60,
        callback = function() self:animate_popup() end,
    }
end

function TrayService:set_popup_height(height)
    self.popup_height = height
    self.popup.minimum_height = height
    self.popup.maximum_height = height
end

function TrayService:animate_popup()
    -- Opening decelerates into place with a slight overshoot, so the popup settles with a little bounce. Closing
    -- accelerates away and is quicker, so it doesn't feel sluggish when dismissed.
    local function ease_out_back(t)
        local overshoot = 1.2
        return 1 + (overshoot + 1) * (t - 1) ^ 3 + overshoot * (t - 1) ^ 2
    end
    local function ease_in_cubic(t)
        return t ^ 3
    end

    local duration_s = self.is_open and 0.25 or 0.15
    self.animation_progress = math.min(1, self.animation_progress + self.animation_timer.timeout / duration_s)

    local target_height = self.is_open and self.popup_full_height or 1
    local ease = self.is_open and ease_out_back or ease_in_cubic
    local height = self.animation_start_height + (target_height - self.animation_start_height) * ease(self.animation_progress)
    self:set_popup_height(math.max(1, math.floor(height)))

    if self.animation_progress == 1 then
        self.animation_timer:stop()
        self.popup.visible = self.is_open
    end
end

function TrayService:toggle_popup()
    self.is_open = not self.is_open

    -- Start animating from the current height, so reversing an unfinished animation doesn't jump
    self.animation_start_height = self.popup_height
    self.animation_progress = 0
    if self.is_open then
        self.popup.screen = screen.primary -- primary screen may have changed since the popup was created
        self.popup.visible = true
    end
    if not self.animation_timer.started then
        self.animation_timer:start()
    end

    for _, widget in pairs(self.statusbar_widgets) do
        widget:refresh() -- its icon shows whether the popup is open
    end
end



----------------------------------------------------------------------------------- Widget creation
function TrayService:create_statusbar_widget(s)
    local widget = services_utils.create_statusbar_widget {
        service = self,
        screen = s,
        get_text = function() return self.is_open and "\u{F0D7}" or "\u{F054}" end,
        on_left_click = function() self:toggle_popup() end,
    }
    self.statusbar_widgets[s] = widget

    local function update_visibility()
        widget.visible = s == screen.primary
    end
    update_visibility()
    utils.connect_signal_for_screen(s, screen, "primary_changed", update_visibility)

    -- Drop the widget together with its screen. Close the popup if it's on that screen, because its button is gone.
    utils.on_screen_removed(s, function()
        self.statusbar_widgets[s] = nil
        if self.is_open and self.popup.screen == s then
            self:toggle_popup()
        end
    end)

    return widget
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = TrayService.new()
    end
    return instance
end
