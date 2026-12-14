local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local script = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/scripts_statusbar/packages.sh"

----------------------------------------------------------------------------------- Basic class definition
local PackagesService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function PackagesService.new()
    return Service.new {
        class = PackagesService,
        friendly_name = "Packages",
        command = script,
        interval = 60,
        global_refresh_signal = "refresh:packages", -- emitted by update_packages.sh
    }
end



----------------------------------------------------------------------------------- Widget creation
function PackagesService:create_statusbar_widget(screen)
    return services_utils.create_statusbar_script_widget {
        service = self,
        screen = screen,
        script = script,
        buttons = { 1, 3 },
    }
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = PackagesService.new()
    end
    return instance
end
