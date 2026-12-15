local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local script = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/scripts_statusbar/audio_switch.sh"

----------------------------------------------------------------------------------- Basic class definition
local AudioSwitchService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function AudioSwitchService.new()
    return Service.new {
        class = AudioSwitchService,
        friendly_name = "Audio switch",
        command = script,
        interval = 10,
    }
end



----------------------------------------------------------------------------------- Widget creation
function AudioSwitchService:create_statusbar_widget(screen)
    return services_utils.create_statusbar_script_widget {
        service = self,
        screen = screen,
        script = script,
        buttons = { 1, 3, 4, 5 },
        on_click_finished = function()
            awesome.emit_signal("volumeChanged")
            awesome.emit_signal("audioSwitched")
        end,
    }
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = AudioSwitchService.new()
    end
    return instance
end
