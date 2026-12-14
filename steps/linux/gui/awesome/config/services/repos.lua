local wibox = require("wibox")
local beautiful = require("beautiful")
local Service = require("services.common.service")
local services_utils = require("services.common.utils")

local tile_size = services_utils.tile_size


----------------------------------------------------------------------------------- Basic class definition
-- Queries state of repositories on this machine. Data is an array of repos with VCS, branches and labels.
local ReposService = Service.derive {
    parse_output = Service.parse_json_output,
}

function ReposService.new()
    return Service.new {
        class = ReposService,
        friendly_name = "Repos",
        command = os.getenv("PAI_SETUP_ROOT") .. "/steps/linux/gui/awesome/get_repos.sh",
        interval = 10,
    }
end



----------------------------------------------------------------------------------- Widget creation
function ReposService:create_home_panel_widget(screen)
    local max_labels = 3 -- labels beyond this count are ignored
    local label_color = "#c94c4c"

    local function create_textbox(color)
        local textbox = wibox.widget.textbox()
        local wrapped = services_utils.wrap_caption(textbox, color)

        function wrapped:set_text(new_text)
            local new_text = new_text or ""
            textbox.text = new_text
            wrapped.visible = new_text ~= ""
        end

        return wrapped
    end

    local function create_row()
        local row = wibox.layout.fixed.horizontal()
        row.spacing = tile_size * 0.03

        row.repo = create_textbox(beautiful.color_gray_dark)
        row.main_branch = create_textbox(beautiful.color_theme)
        row.current_branch = create_textbox(beautiful.color_theme)
        row:add(row.repo, row.main_branch, row.current_branch)

        row.labels = {}
        for i = 1, max_labels do
            row.labels[i] = create_textbox(label_color, "")
            row:add(row.labels[i])
        end
        return row
    end

    local function update_row(row, item)
        if item.vcs == "git" then
            row.repo:set_text(" " .. item.path)
            row.main_branch:set_text(" " .. item.main_branch)
            row.current_branch:set_text(" " .. item.current_branch)
        else
            row.repo:set_text("  " .. item.path)
            row.main_branch:set_text(nil)
            row.current_branch:set_text(nil)
        end

        for i = 1, max_labels do
            row.labels[i]:set_text(item.labels[i])
        end
    end

    return services_utils.create_home_panel_rows_widget {
        service = self,
        screen = screen,
        create_row = create_row,
        update_row = update_row,
        empty_results_widget = nil,
        horizontal_layout = false,
        center_vertically = false,
        center_horizontally = false,
        scroll = false,
    }
end


----------------------------------------------------------------------------------- Singleton access
local instance = nil
return function()
    if instance == nil then
        instance = ReposService.new()
    end
    return instance
end
