local wibox = require("wibox")
local beautiful = require("beautiful")
local widget_wrappers = require("widget.wrappers")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")


----------------------------------------------------------------------------------- Basic class definition
-- Queries usage of mounted filesystems. Data is an array of mounts with paths and sizes in GiB.
local DiskUsageService = Service.derive {
    parse_output = Service.parse_json_output,
}

function DiskUsageService.new()
    return Service.new {
        class = DiskUsageService,
        friendly_name = "Disk usage",
        command = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/awesome/get_disk_usage.sh",
        interval = 5,
    }
end



----------------------------------------------------------------------------------- Widget creation
local function create_arcchart_widget(home_panel)
    local text_widget = wibox.widget {
        widget = wibox.widget.textbox,
        text   = '?%',
        align = 'center',
        font = "sans " .. tostring(home_panel.tile_size * 0.06)
    }
    local chart_widget = wibox.container.arcchart(text_widget)
    chart_widget.thickness = home_panel.tile_size * 0.1
    chart_widget.bg = beautiful.color_gray_dark
    chart_widget.colors = { beautiful.color_theme }
    chart_widget.min_value = 0
    chart_widget.max_value = 1
    chart_widget.value = 0.5
    chart_widget.forced_width = home_panel.tile_size * 0.5
    chart_widget.forced_height = home_panel.tile_size * 0.5
    chart_widget.update = function(_, value)
        chart_widget.value = value
        text_widget.text = string.format("%.1f%%", value * 100)
    end
    return chart_widget
end

function DiskUsageService:create_home_panel_widget(home_panel)
    local function create_label()
        return wibox.widget {
            widget = wibox.widget.textbox,
            text   = "?",
            align  = 'center',
            font   = "sans " .. tostring(home_panel.tile_size * 0.06),
        }
    end

    local function create_row()
        local vertical = wibox.layout.fixed.vertical()
        local row = widget_wrappers.horizontal_margin(vertical, home_panel.tile_size * 0.08)
        row = wibox.widget(row)
        row.spacing = home_panel.tile_size * 0.02
        row.chart = create_arcchart_widget(home_panel)
        row.mount = create_label()
        row.device = create_label()
        row.usage = create_label()
        vertical:add(row.chart, row.mount, row.device, row.usage)
        return row
    end

    local function update_row(row, item)
        row.chart:update(item.used_gb / item.total_gb)
        row.mount.text = "Mount: " .. item.mount_path
        row.device.text = "Device: " .. item.device_path
        row.usage.text = "Used: " .. item.used_gb .. "GiB / " .. item.total_gb .. "GiB"
    end

    return services_utils.create_home_panel_rows_widget {
        service = self,
        home_panel = home_panel,
        create_row = create_row,
        update_row = update_row,
        empty_results_widget = nil,
        horizontal_layout = true,
        center_vertically = true,
        center_horizontally = false,
        scroll = false,
    }
end


----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = DiskUsageService.new()
    end
    return instance
end
