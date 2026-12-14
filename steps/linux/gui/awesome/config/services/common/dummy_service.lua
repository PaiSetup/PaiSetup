local wibox = require("wibox")
local Service = require("services.common.service")

----------------------------------------------------------------------------------- Basic class definition
-- Stand-in for a service that's disabled on this machine (e.g. its app isn't installed). It never runs anything and
-- creates empty widgets, so callers don't need to check whether the real service is enabled. Its widgets never
-- report being visible, so its timer only marks it stale and the command is never run.
local DummyService = Service.derive {
    parse_output = Service.parse_raw_output,
}

function DummyService.new()
    return Service.new {
        class = DummyService,
        friendly_name = "Dummy",
        command = function() return nil end,
        interval = 3600,
    }
end

function DummyService.create_or_dummy(env_name, create_service)
    if os.getenv(env_name) == "1" or true then
        return create_service()
    else
        return DummyService.new()
    end
end



----------------------------------------------------------------------------------- Widget creation
function DummyService:create_statusbar_widget(screen)
    local widget = wibox.widget.textbox()
    widget.visible = false
    function widget:setup_my_foreground(foreground) end -- called by widget_wrappers.grp()
    return widget
end

function DummyService:create_home_panel_widget(screen)
    local widget = wibox.widget.textbox()
    widget.visible = false
    return widget
end

return DummyService
