local awful = require("awful")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

----------------------------------------------------------------------------------- Basic class definition
local DateService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function DateService.new()
    return Service.new {
        class = DateService,
        friendly_name = "Date",
        command = function() return os.date("%d %b %R") end,
        interval = 30,
    }
end


----------------------------------------------------------------------------------- Widget creation
function DateService:create_statusbar_widget(screen)
    local function get_text()
        return "\u{F017} " .. (self.data or "")
    end

    local function get_info(show)
        -- Download today's unusual holidays from kalbi.pl. They're listed as links in the line following the header.
        -- Urls contain Polish month names in genitive case, e.g. https://www.kalbi.pl/14-grudnia
        local kalbi_months = {
            "stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca",
            "lipca", "sierpnia", "wrzesnia", "pazdziernika", "listopada", "grudnia",
        }
        local now = os.date("*t")
        local url = string.format("https://www.kalbi.pl/%d-%s", now.day, kalbi_months[now.month])
        awful.spawn.easy_async({ "curl", "-fsL", "-A", "Mozilla/5.0", url }, function(stdout, _, _, exit_code)
            if exit_code ~= 0 then
                show("Failed to download " .. url)
                return
            end

            local _, header_end = stdout:find("Nietypowe święta:", 1, true)
            local holidays_line = header_end and stdout:match("\n([^\n]*)", header_end) or ""
            local holidays = {}
            for holiday in holidays_line:gmatch('title="([^"]+)"') do
                table.insert(holidays, holiday)
            end

            if #holidays == 0 then
                show("No unusual holidays found on " .. url)
            else
                show(table.concat(holidays, "\n"))
            end
        end)
    end

    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = get_text,
        get_info = get_info,
    }
end



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = DateService.new()
    end
    return instance
end
