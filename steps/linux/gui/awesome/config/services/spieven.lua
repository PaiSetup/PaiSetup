local awful = require("awful")
local gears = require("gears")
local wibox = require("wibox")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

----------------------------------------------------------------------------------- Basic class definition
-- Queries warnings from Spieven tasks scheduled by PaiSetup. Data is an array of warnings, each with a title,
-- description and summary (a single line).
local SpievenService = Service.derive {
    parse_output = Service.parse_json_output,
}

function SpievenService.new()
    return Service.new {
        class = SpievenService,
        friendly_name = "Spieven",
        command = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/spieven/spieven_checks.py json",
        interval = 4,
        global_refresh_signal = "refresh:warnings", -- emitted by scripts which fix problems reported by checks
    }
end



----------------------------------------------------------------------------------- Widget creation
function SpievenService:create_statusbar_widget(screen)
    local function get_text()
        if self.data == nil then
            return "?"
        elseif #self.data > 0 then
            return "⚠️ "
        else
            return ""
        end
    end

    local function get_info(show)
        if #self.data == 0 then
            show("✅ No warnings")
            return
        end
        local lines = {}
        for _, warning in ipairs(self.data) do
            table.insert(lines, warning.summary)
        end
        show(table.concat(lines, "\n"))
    end

    local function rerun_checks()
        -- Rerun all Spieven tasks, so their results are current. Then refresh, giving quicker checks a moment to finish.
        awful.spawn.easy_async("spieven refresh --tags PaiSetup", function()
            awful.spawn({ "notify-send", self.friendly_name, "Spieven tasks refreshed" })
            gears.timer.start_new(0.2, function()
                self:refresh()
                return false -- don't repeat
            end)
        end)
    end

    return services_utils.create_statusbar_widget {
        service = self,
        screen = screen,
        get_text = get_text,
        get_info = get_info,
        on_left_click = rerun_checks,
    }
end

function SpievenService:create_home_panel_widget(home_panel)
    local function create_textbox(color, initial_text)
        local text = wibox.widget.textbox()
        text.text = initial_text
        local row = services_utils.wrap_caption(home_panel, text, color)
        row.text = text
        return row
    end

    local function create_row()
        return create_textbox("#8B8000", "")
    end

    local function update_row(row, warning)
        row.text.text = "⚠️ " .. warning.summary
    end

    local empty_results_widget = create_textbox("#008800", "✅ No warnings")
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



----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = SpievenService.new()
    end
    return instance
end
