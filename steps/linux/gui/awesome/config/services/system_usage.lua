local wibox = require("wibox")
local beautiful = require("beautiful")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local tile_size = services_utils.tile_size


----------------------------------------------------------------------------------- Basic class definition
-- Queries CPU usage. Data is an array of {name, usage} entries, where usage is in range [0, 1].
local SystemUsageService = Service.derive {
    parse_output = function(self, stdout)
        local result = {}
        for line in stdout:gmatch("[^\r\n]+") do
            local name, idle = line:match("(%S+)%s+(%S+)")
            table.insert(result, { name = name, usage = 1 - tonumber(idle) / 100 })
        end
        return result
    end,
}

function SystemUsageService.new()
    return Service.new {
        class = SystemUsageService,
        friendly_name = "System usage",
        command = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/awesome/get_cpu_idle.sh",
        interval = 2,
    }
end



----------------------------------------------------------------------------------- Widget creation
local function create_horizontal_progress_bar_widget()
    local chart_widget = wibox.widget {
        widget = wibox.widget.progressbar,
        max_value     = 1,
        value         = 0.5,
        forced_height = tile_size * 0.1,
        background_color = beautiful.color_gray_dark,
        color = beautiful.color_theme,
    }
    local text_widget = wibox.widget {
        widget = wibox.widget.textbox,
        text   = '?%',
        align = 'center',
        font = "sans " .. tostring(tile_size * 0.08)
    }
    local widget = wibox.widget {
        chart_widget,
        text_widget,
        layout = wibox.layout.stack
    }
    widget.update = function(_, value)
        chart_widget:set_value(value)
        text_widget.text = tostring(value * 100) .. "%"
    end
    return widget
end

function SystemUsageService:create_home_panel_widget(screen)
    local rows_layout = wibox.layout.fixed.vertical()
    rows_layout.spacing = tile_size * 0.03

    local widget = wibox.widget {
        rows_layout,
        fill_horizontal = true,
        valign = "center",
        widget = wibox.container.place,
    }
    widget.my_bars = {}

    -- Rows are created once, on first data, so captions can be aligned to the widest one.
    local function create_rows(data)
        local captions = {}
        local max_width = 0
        for _, item in ipairs(data) do
            local caption = wibox.widget.textbox()
            caption.text = item.name
            caption.font = "sans " .. tostring(tile_size * 0.07)
            table.insert(captions, caption)

            local w = caption:get_preferred_size(screen)
            max_width = math.max(max_width, w)

            table.insert(widget.my_bars, create_horizontal_progress_bar_widget())
        end

        for i, caption in ipairs(captions) do
            caption.forced_width = max_width + tile_size * 0.1  -- includes the gap before the bar
            local row = wibox.layout.align.horizontal()
            row:set_first(caption)
            row:set_second(widget.my_bars[i])
            rows_layout:add(row)
        end
    end

    widget.my_on_data_updated = function()
        local data = self.data
        if data ~= nil then
            if #widget.my_bars == 0 then
                create_rows(data)
            end
            for i, item in ipairs(data) do
                if widget.my_bars[i] ~= nil then
                    widget.my_bars[i]:update(item.usage)
                end
            end
        end
    end
    self:weak_connect_signal("service_data_updated", widget.my_on_data_updated)
    widget.my_on_data_updated()

    services_utils.track_home_panel_visibility(self, screen)
    return widget
end


----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = SystemUsageService.new()
    end
    return instance
end
