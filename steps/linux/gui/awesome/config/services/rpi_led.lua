local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local dpi = require("beautiful.xresources").apply_dpi
local create_toggle_button = require("widget.toggle_button")
local Service = require("services.common.service")
local DummyService = require("services.common.dummy_service")
local services_utils = require("services.common.utils")

local client_dir = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/rpi_led/client"

----------------------------------------------------------------------------------- Basic class definition
-- Controls LED strips connected to a Raspberry Pi. The strips are divided into sections, which can be enabled
-- independently. Data is a table with brightness (0-1) and enabled_sections (bitmask, bit 0 is section 1).
local RpiLedService = Service.derive {
    parse_output = function(self, stdout)
        local lines = stdout:gmatch("[^\r\n]+")
        local brightness = tonumber(lines())
        local enabled_sections = tonumber(lines())
        if brightness == nil or enabled_sections == nil then
            return nil
        end
        return { brightness = brightness, enabled_sections = enabled_sections }
    end,
}

function RpiLedService.new()
    return Service.new {
        class = RpiLedService,
        friendly_name = "RPI LED",
        command = client_dir .. "/query_rpi_led.py --brightness --sections",
        interval = 3,
    }
end

function RpiLedService:send_state()
    -- Changes are applied to data right away, so widgets on other screens show them before the next query
    local command = string.format("%s/update_rpi_led.py -s %d -b %s", client_dir, self.data.enabled_sections, self.data.brightness)
    awful.spawn(command)
    self:emit_signal("service_data_updated")
end

function RpiLedService:is_section_enabled(index)
    local mask = 1 << (index - 1)
    return self.data ~= nil and (self.data.enabled_sections & mask) ~= 0
end

function RpiLedService:set_section_enabled(index, value)
    if self.data == nil then
        return -- state wasn't queried yet, we don't know the other sections
    end
    local mask = 1 << (index - 1)
    if value then
        self.data.enabled_sections = self.data.enabled_sections | mask
    else
        self.data.enabled_sections = self.data.enabled_sections & (~mask)
    end
    self:send_state()
end

function RpiLedService:set_brightness(value)
    if self.data == nil then
        return -- state wasn't queried yet, we don't know the sections
    end
    self.data.brightness = value / 100
    self:send_state()
end



----------------------------------------------------------------------------------- Widget creation
function RpiLedService:create_home_panel_widget(screen)
    -- Widgets are updated from the service's data. While doing so, their callbacks must not send the state back.
    -- This also applies during construction, because toggle buttons call their callback with the initial value.
    local is_updating_from_data = true

    local function create_section_button(icon, index)
        return create_toggle_button(icon, beautiful.color_theme, beautiful.color_gray_dark, false, function(_, value)
            if not is_updating_from_data then
                self:set_section_enabled(index, value)
            end
        end)
    end

    local section_buttons = {
        create_section_button("\u{F8DE}", 1), -- speakers, PaiIconGlyphs
        create_section_button("\u{F108}", 2), -- monitor, FontAwesome
        create_section_button("\u{F8DE}", 3), -- speakers, PaiIconGlyphs
    }

    local brightness_slider = wibox.widget.slider()
    brightness_slider.bar_shape = gears.shape.rounded_rect
    brightness_slider.bar_height = dpi(10)
    brightness_slider.bar_color = beautiful.color_gray_dark
    brightness_slider.handle_color = beautiful.color_theme
    brightness_slider.handle_shape = gears.shape.circle
    brightness_slider.handle_width = dpi(25)
    brightness_slider:connect_signal("property::value", function()
        if not is_updating_from_data then
            self:set_brightness(brightness_slider.value)
        end
    end)

    local buttons_layout = wibox.layout.flex.horizontal()
    buttons_layout.spacing = dpi(10)
    for _, button in ipairs(section_buttons) do
        buttons_layout:add(button)
    end
    local widget = wibox.layout.flex.vertical()
    widget:add(buttons_layout)
    widget:add(wibox.layout.fixed.horizontal(brightness_slider))

    is_updating_from_data = false

    local function update()
        if self.data == nil then
            return
        end
        is_updating_from_data = true
        for index, button in ipairs(section_buttons) do
            button:set_is_clicked(self:is_section_enabled(index))
        end
        brightness_slider.value = self.data.brightness * 100
        is_updating_from_data = false
    end

    -- Connect to the service. Callbacks are connected weakly, so they're stored in the widget to keep them alive
    -- exactly as long as the widget is.
    widget.my_service_callbacks = { -- my custom field, not a part of AwesomeWM
        service_data_updated = update,
    }
    for signal, callback in pairs(widget.my_service_callbacks) do
        self:weak_connect_signal(signal, callback)
    end
    services_utils.track_home_panel_visibility(self, screen)
    update()

    return widget
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = DummyService.create_or_dummy("IS_RPI_LED_ENABLED", RpiLedService.new) -- set by RpiLedStep
    end
    return instance
end
