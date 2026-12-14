local awful = require("awful")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local pai_setup_root = os.getenv("PAI_SETUP_ROOT")
local terminal = os.getenv("TERMINAL_CMD")
local trash_dir = os.getenv("HOME") .. "/.local/share/Trash"

----------------------------------------------------------------------------------- Basic class definition
local TrashService = Service.derive {
    parse_output = function(self, stdout) return tonumber(stdout:match("^(%d+)")) end, -- size in bytes
}

function TrashService.new()
    return Service.new {
        class = TrashService,
        friendly_name = "Trash",
        command = "du -sb '" .. trash_dir .. "'",
        interval = 60,
    }
end



----------------------------------------------------------------------------------- Widget creation
function TrashService:create_statusbar_widget(screen)
    local function get_text()
        local threshold = 5 * 1024 * 1024 * 1024
        if self.data ~= nil and self.data >= threshold then
            return "\u{F829}"
        end
        return "\u{F1F8}"
    end

    local function get_info(show)
        local size = self.data
        local units = { "B", "KiB", "MiB", "GiB", "TiB" }
        local unit_index = 1
        while size >= 1024 and unit_index < #units do
            size = size / 1024
            unit_index = unit_index + 1
        end
        show(string.format("%s contains %.1f%s", trash_dir, size, units[unit_index]))
    end

    local function access_trash()
        -- Refresh the service and the spieven Trash warning once the terminal is closed
        local command = terminal .. " " .. pai_setup_root .. "/steps/linux/gui/scripts/access_trash.sh"
        awful.spawn.easy_async(command, function()
            self:refresh()
            awful.spawn({ pai_setup_root .. "/steps/linux/gui/scripts/refresh_statusbar.sh", "Trash", "refresh:warnings" })
        end)
    end

    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = get_text,
        get_info = get_info,
        on_left_click = access_trash,
    }
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = TrashService.new()
    end
    return instance
end
