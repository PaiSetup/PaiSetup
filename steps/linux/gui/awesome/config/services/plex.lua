local awful = require("awful")
local gears = require("gears")
local Service = require("services.common.service")
local DummyService = require("services.common.dummy_service")
local services_utils = require("services.common.utils")

local unit = "plexmediaserver.service"
local url = "http://localhost:32400/"

----------------------------------------------------------------------------------- Basic class definition
local PlexService = Service.derive {
    parse_output = Service.parse_trimmed_output, -- state of the unit, e.g. "active", "inactive", "deactivating"
}

function PlexService.new()
    local self = Service.new {
        class = PlexService,
        friendly_name = "Plex",
        command = "systemctl is-active " .. unit,
        interval = 60,
    }
    self.is_toggling = false -- set while systemctl start/stop is running
    self:inc_visibility() -- always visible, the refcount never goes back to 0
    return self
end

function PlexService:toggle(on_finished)
    -- Starts or stops Plex, depending on its current state. Ignored while a previous toggle is still running, because
    -- systemctl can take a long time and a second toggle would revert the first one. on_finished is a function without
    -- parameters, called when the toggle is done. It's not called if the toggle is ignored.
    if self.is_toggling then
        return
    end
    self.is_toggling = true

    -- Query the state again, the last one may be outdated
    awful.spawn.easy_async("systemctl is-active " .. unit, function(stdout)
        local was_running = self:parse_output(stdout) == "active"
        local command = "sudo systemctl " .. (was_running and "stop " or "start ") .. unit
        awful.spawn.easy_async(command, function(_, _, _, exit_code)
            self.is_toggling = false
            on_finished()
            self:refresh()

            if was_running then
                return
            end
            if exit_code == 0 then
                awful.spawn({ "notify-send", self.friendly_name, "Plex is running. Access it at " .. url })
                gears.timer.start_new(2, function()
                    awful.spawn.with_shell("$BROWSER " .. url)
                    return false -- don't repeat
                end)
            else
                awful.spawn({ "notify-send", self.friendly_name, "Failed to start " .. unit .. ". Wait for a few seconds and try again." })
                awful.spawn("sudo systemctl stop " .. unit)
            end
        end)
    end)
end



----------------------------------------------------------------------------------- Widget creation
function PlexService:create_statusbar_widget(screen)
    -- Braille spinner, displayed in a loop while a toggle started from this widget is running
    local animation_frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
    local animation_frame = 0 -- 0 when not animating

    local function get_text()
        if animation_frame > 0 then
            return animation_frames[animation_frame]
        elseif self.data == "active" then
            return "\u{1F7E0}"
        else
            return "\u{F8DF}"
        end
    end

    local function get_info(show)
        if self.data == "active" then
            show("Service " .. unit .. " is running. Access Plex at " .. url)
        else
            show("Service " .. unit .. " is " .. self.data)
        end
    end

    local widget = nil
    local animation_timer = gears.timer {
        timeout = 0.15,
        callback = function()
            animation_frame = animation_frame % #animation_frames + 1
            widget:refresh()
        end,
    }

    local function toggle()
        if self.is_toggling then
            return -- the toggle would be ignored, so don't animate
        end
        animation_timer:start()
        self:toggle(function()
            animation_timer:stop()
            animation_frame = 0
            widget:refresh()
        end)
    end

    widget = services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = get_text,
        get_info = get_info,
        on_left_click = toggle,
    }
    return widget
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = DummyService.create_or_dummy("IS_PLEX_ENABLED", PlexService.new) -- set by PlexStep
    end
    return instance
end
