local Service = require("services.common.service")
local services_utils = require("services.common.utils")

----------------------------------------------------------------------------------- Basic class definition
local MemoryService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function MemoryService.new()
    return Service.new {
        class = MemoryService,
        friendly_name = "Memory",
        command = function()
            -- Used memory in MiB, computed the same way as by free (total - available)
            local file = io.open("/proc/meminfo", "r")
            local meminfo = file:read("a")
            file:close()
            local total_kb = tonumber(meminfo:match("MemTotal:%s+(%d+)"))
            local available_kb = tonumber(meminfo:match("MemAvailable:%s+(%d+)"))
            return (total_kb - available_kb) // 1024
        end,
        interval = 5,
    }
end



----------------------------------------------------------------------------------- Widget creation
function MemoryService:create_statusbar_widget(screen)
    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = function()
            if self.data == nil then
                return "\u{F538}"
            end
            return string.format("\u{F538} %dMiB used", self.data)
        end,
    }
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = MemoryService.new()
    end
    return instance
end
