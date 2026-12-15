local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local dpi = require("beautiful.xresources").apply_dpi
local markup_utils = require("utils.markup")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local scripts_dir = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/scripts"

----------------------------------------------------------------------------------- Basic class definition
local VolumeService = Service.derive {
    parse_output = function(self, stdout)
        -- pamixer prints a line like "false 44"
        local is_muted, volume = stdout:match("^(%S+)%s+(%d+)")
        if volume == nil then
            return nil
        end
        return { is_muted = is_muted == "true", volume = tonumber(volume) }
    end,
}

function VolumeService.new()
    return Service.new {
        class = VolumeService,
        friendly_name = "Volume",
        command = "pamixer --get-mute --get-volume",
        interval = 60,
        global_refresh_signal = "volumeChanged",
    }
end



----------------------------------------------------------------------------------- Widget creation
function VolumeService:create_statusbar_widget(screen)
    local function get_text()
        if self.data == nil then
            return "?"
        end

        local icon
        if self.data.is_muted then
            icon = "\u{F6A9}"
        elseif self.data.volume >= 60 then
            icon = "\u{F028}"
        elseif self.data.volume > 0 then
            icon = "\u{F027}"
        else
            icon = "\u{F026}"
        end
        return string.format("%s %3d%%", icon, self.data.volume)
    end

    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = get_text,
        on_left_click = function() awful.spawn(scripts_dir .. "/toggle_app.sh pavucontrol") end,
        on_scroll_up = function() awful.spawn(scripts_dir .. "/set_volume.sh 2 1 0") end,
        on_scroll_down = function() awful.spawn(scripts_dir .. "/set_volume.sh 1 1 0") end,
    }
end



function VolumeService:create_popup_widget(s)
    -- Creates a popup with a vertical volume bar, displayed near the top right corner of the screen. It's shown for a
    -- moment whenever the volume is changed with keyboard (set_volume.sh emits volumeBarShow), but only on the focused
    -- screen.
    local widget = wibox.widget {
        -- The 'align' layout appropriately sizes first and third widgets and the rest of size
        -- goes to the second widget. We want to have a progress bar take most of the space
        -- and the text below to be small. We need to create a dummy first widget to satisfy this.
        layout = wibox.layout.align.vertical,
        {
            widget = wibox.container.constraint,
            width  = 0,
            height = 0,
        },
        {
            direction     = 'east',
            layout        = wibox.container.rotate,
            {
                widget = wibox.widget.progressbar,
                id         = "bar",
                value         = 0.5,
                background_color = beautiful.color_gray_light,
                color = beautiful.color_theme,
            },
        },
        {
            layout = wibox.layout.stack,
            {
                widget = wibox.widget.textbox,
                id = "text_percentage",
                markup   = "??",
                align = "center",
                font = "sans " .. tostring(20),
            },
            {
                widget = wibox.widget.textbox,
                id = "text_x",
                markup = markup_utils.wrap_span("X", "#000000"),
                align = "center",
                font = "sans " .. tostring(20),
            },
        },
    }

    local popup = wibox {
        screen = s,
        width = dpi(50, s),
        height = dpi(200, s),
        ontop = true,
        visible = false,
        widget = widget,
    }
    popup:connect_signal("button::press", function()
        popup.visible = false
    end)

    local function update_geometry()
        local screen_pos_percentage_x = 0.96
        local screen_pos_percentage_y = 0.06
        local geometry = s.geometry
        popup.x = geometry.x + screen_pos_percentage_x * geometry.width
        popup.y = geometry.y + screen_pos_percentage_y * geometry.height
    end
    update_geometry()
    s:connect_signal("property::geometry", update_geometry) -- this also keeps the popup alive as long as the screen

    local hide_timer = gears.timer {
        timeout = 1.4,
        single_shot = true,
        callback = function()
            popup.visible = false
        end,
    }

    local function update()
        if self.data == nil then
            return
        end
        widget:get_children_by_id("bar")[1].value = self.data.volume / 100
        local text_color = self.data.is_muted and "#aaaaaa" or "#ffffff"
        widget:get_children_by_id("text_percentage")[1].markup = markup_utils.wrap_span(tostring(self.data.volume), text_color)
        widget:get_children_by_id("text_x")[1].visible = self.data.is_muted
    end

    local function show()
        if awful.screen.focused() == s then
            popup.visible = true
            hide_timer:again()
        end
    end

    -- Connect to the service. Callbacks are connected weakly, so they're stored in the popup to keep them alive
    -- exactly as long as the popup is.
    popup.my_service_callbacks = { -- my custom field, not a part of AwesomeWM
        service_data_updated = update,
    }
    for signal, callback in pairs(popup.my_service_callbacks) do
        self:weak_connect_signal(signal, callback)
    end
    update()

    -- Global signals cannot be connected weakly, so disconnect when the screen is gone. Otherwise the popup would be
    -- kept alive forever. The removal handler references the popup too, so it disconnects itself as well.
    awesome.connect_signal("volumeBarShow", show)
    local function on_screen_removed(removed_screen)
        if removed_screen == s then
            awesome.disconnect_signal("volumeBarShow", show)
            screen.disconnect_signal("removed", on_screen_removed)
        end
    end
    screen.connect_signal("removed", on_screen_removed)

    return popup
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = VolumeService.new()
    end
    return instance
end
