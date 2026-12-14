local Service = require("services.service")
local services_utils = require("services.utils")

local script = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/scripts_statusbar/volume.sh"

----------------------------------------------------------------------------------- Basic class definition
local VolumeService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function VolumeService.new()
    return Service.new {
        class = VolumeService,
        friendly_name = "Volume",
        command = script,
        interval = 60,
        global_refresh_signal = "volumeChanged",
    }
end



----------------------------------------------------------------------------------- Widget creation
function VolumeService:create_statusbar_widget(screen)
    return services_utils.create_statusbar_script_widget {
        service = self,
        screen = screen,
        script = script,
        buttons = { 1, 4, 5 },
        on_click_finished = function() awesome.emit_signal("volumeChanged") end,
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
