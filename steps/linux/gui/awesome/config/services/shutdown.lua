local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local keygrabber = require("awful.keygrabber")
local dpi = require("beautiful.xresources").apply_dpi
local widget_wrappers = require("widget.wrappers")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")
local utils = require("utils.utils")

local scripts_dir = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/scripts"
local terminal = os.getenv("TERMINAL_CMD")

----------------------------------------------------------------------------------- Basic class definition
-- Gives access to the shutdown popup. There's nothing to query, so the command is a dummy. The popup is a single
-- instance shown on the primary screen, no matter which screen's widget opened it. It can be controlled with mouse
-- or with arrows, Enter and Escape.
local ShutdownService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function ShutdownService.new()
    local self = Service.new {
        class = ShutdownService,
        friendly_name = "Shutdown",
        command = function() return "" end,
        interval = 3600,
    }
    self.selection = 0 -- index of the focused button
    self.keygrabber = nil -- set while the popup is open
    self:create_popup()
    return self
end



----------------------------------------------------------------------------------- Popup
function ShutdownService:create_popup()
    local function create_button(icon, caption, callback)
        local widget = {
            widget = wibox.widget.textbox,
            text = icon,
            forced_height = dpi(100),
            forced_width = dpi(100),
            align = "center",
            valign = "center",
            font = "sans 50",
        }
        widget = widget_wrappers.margin(widget, dpi(10))
        widget = widget_wrappers.border(widget, gears.shape.rounded_rect, dpi(3), beautiful.color_gray_light)
        widget = wibox.widget(widget)
        widget.callback = callback -- custom fields, not a part of AwesomeWM
        widget.caption = caption
        return widget
    end

    self.buttons = {
        create_button("\u{F057}", "Cancel",              function()                               end),
        create_button("\u{F011}", "Shutdown",            function() awful.spawn("shutdown now")   end),
        create_button("\u{F358}", "Update and shutdown", function()
            local update_command = terminal .. " sh -c '" .. scripts_dir .. "/update_packages.sh 0'"
            local time_before_shutdown = 3 -- not really needed, but it doesn't hurt
            awful.spawn.easy_async_with_shell(update_command, function()
                gears.timer.start_new(time_before_shutdown, function() awful.spawn("shutdown now") end)
            end)
        end),
        create_button("\u{F0E2}", "Reboot",              function() awful.spawn("reboot")         end),
        create_button("\u{F11B}", "Reboot to Windows",   function()
            awful.spawn(terminal .. " sh -c '" .. scripts_dir .. "/reboot_to_windows.sh'")
        end),
        create_button("\u{F2F5}", "Exit GUI",            function() awful.spawn("pkill awesome")  end),
    }

    -- Clicking a button focuses it, clicking a focused button activates it
    for index, button in ipairs(self.buttons) do
        button:buttons(awful.button({ }, 1, function()
            if self.selection == index then
                self:activate_selection()
            else
                self:select(index)
            end
        end))
    end

    self.selected_caption = wibox.widget.textbox()
    self.selected_caption.align = "center"
    self.selected_caption.valign = "center"
    self.selected_caption.font = "sans 20"

    local main_widget = {
        layout = wibox.layout.fixed.vertical,
        spacing = dpi(10),
        gears.table.join(
            {
                layout = wibox.layout.fixed.horizontal,
                spacing = dpi(10),
            },
            self.buttons
        ),
        self.selected_caption,
    }

    self.popup = awful.popup {
        widget    = widget_wrappers.margin(main_widget, dpi(5)),
        ontop     = true,
        screen    = screen.primary,
        placement = awful.placement.centered,
        shape     = gears.shape.rounded_rect,
        visible   = false,
        bg        = beautiful.color_gray_dark,
    }
    utils.move_off_removed_screens(self.popup)
end

function ShutdownService:select(index)
    self.selection = index
    for i, button in ipairs(self.buttons) do
        button.bg = (i == index) and beautiful.color_theme or beautiful.color_gray_light
    end
    self.selected_caption.text = self.buttons[index].caption
end

function ShutdownService:activate_selection()
    local callback = self.buttons[self.selection].callback
    self:close_popup()
    callback()
end

function ShutdownService:open_popup()
    self.popup.screen = screen.primary -- primary screen may have changed since the popup was created
    self.popup.visible = true
    self:select(1)
    self.keygrabber = keygrabber.run(function(_, key, event)
        if event ~= "press" then
            return
        end
        if key == "Left" then
            self:select((self.selection - 2) % #self.buttons + 1)
        elseif key == "Right" then
            self:select(self.selection % #self.buttons + 1)
        elseif key == "Escape" then
            self:close_popup()
        elseif key == "Return" or key == " " then
            self:activate_selection()
        end
    end)
end

function ShutdownService:close_popup()
    self.popup.visible = false
    keygrabber.stop(self.keygrabber)
    self.keygrabber = nil
end

function ShutdownService:toggle_popup()
    if self.popup.visible then
        self:close_popup()
    else
        self:open_popup()
    end
end



----------------------------------------------------------------------------------- Widget creation
function ShutdownService:create_statusbar_widget(screen)
    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = function() return "\u{F011}" end,
        on_left_click = function() self:toggle_popup() end,
    }
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = ShutdownService.new()
    end
    return instance
end
