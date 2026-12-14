local awful = require("awful")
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



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = VolumeService.new()
    end
    return instance
end
