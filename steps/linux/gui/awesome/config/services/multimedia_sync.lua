local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local beautiful = require("beautiful")
local markup_utils = require("utils.markup")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local script = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/encryption/sync_multimedia.sh"
local terminal = os.getenv("TERMINAL_CMD")

----------------------------------------------------------------------------------- Basic class definition
local MultimediaSyncService = Service.derive {
    parse_output = Service.parse_json_output,
}

function MultimediaSyncService.new()
    return Service.new {
        class = MultimediaSyncService,
        friendly_name = "Multimedia sync",
        command = script .. " query",
        interval = 90,
    }
end



----------------------------------------------------------------------------------- Widget creation
function MultimediaSyncService:create_home_panel_widget(home_panel)
    local function create_textbox(color, initial_text)
        local text = wibox.widget.textbox()
        text.text = initial_text
        local row = services_utils.wrap_caption(home_panel, text, color)
        row.text = text
        return row
    end

    local function create_row()
        return create_textbox(beautiful.color_gray_dark, "")
    end

    local function update_row(row, item)
        local text = string.format("%s: %d (%.2fMiB)", gears.string.xml_escape(item.caption), item.count, item.sizeMb)
        local color = (item.count == 0) and beautiful.color_gray_light or beautiful.color_font
        row.text.markup = markup_utils.wrap_span(text, color, nil)
    end

    local empty_results_widget = create_textbox("#008800", "✅ Nothing to sync")
    empty_results_widget.text.font = "sans " .. tostring(home_panel.tile_size * 0.1)

    return services_utils.create_home_panel_rows_widget {
        service = self,
        home_panel = home_panel,
        create_row = create_row,
        update_row = update_row,
        empty_results_widget = empty_results_widget,
        horizontal_layout = false,
        center_vertically = true,
        center_horizontally = true,
        scroll = false,
    }
end

function MultimediaSyncService:create_statusbar_widget(screen)
    local function get_text()
        for _, item in ipairs(self.data or {}) do
            if item.count > 0 then
                return "\u{F0EE}"
            end
        end
        return "\u{F0C2}"
    end

    local function get_info(show)
        local lines = {}
        for _, item in ipairs(self.data) do
            table.insert(lines, string.format("%s: %d (%.2fMiB)", item.caption, item.count, item.sizeMb))
        end
        show(table.concat(lines, "\n"))
    end

    local function upload()
        awful.spawn({ "notify-send", self.friendly_name, "Upload started" })
        awful.spawn.easy_async(terminal .. " " .. script .. " upload", function()
            awful.spawn({ "notify-send", self.friendly_name, "Upload finished" })
            self:refresh()
        end)
    end

    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = get_text,
        get_info = get_info,
        on_left_click = upload,
    }
end



----------------------------------------------------------------------------------- Basic Service class definition
local instance = nil
return function()
    if instance == nil then
        instance = MultimediaSyncService.new()
    end
    return instance
end
