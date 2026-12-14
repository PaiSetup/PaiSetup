----------------------------------------------------------------------------------- Module imports
-- If LuaRocks is installed, make sure that packages installed through it are
-- found (e.g. lgi). If LuaRocks is not installed, do nothing.
pcall(require, "luarocks.loader")

-- Standard awesome library
local gears = require("gears")
local awful = require("awful")
local wibox = require("wibox")
local beautiful = require("beautiful")
local naughty = require("naughty")
local menubar = require("menubar")
local hotkeys_popup = require("awful.hotkeys_popup")
local dpi = require("beautiful.xresources").apply_dpi

-- Enable hotkeys help widget for VIM and other apps
require("awful.autofocus")

-- when client with a matching name is opened:
require("awful.hotkeys_popup.keys")

-- Custom utility functions
local widget_wrappers = require("widget.wrappers")
local markup_utils = require("utils.markup")
local utils = require("utils.utils")
local rules_utils = require("utils.rules")
local app_keybindings = require("utils.app_keybindings")

-- Custom widgets
local create_script_widget = require("widget.script_widget")
local create_callback_widget = require("widget.callback_widget")
local HomePanel = require("widget.home_panel")
local create_greeting_tile = require("widget.greeting_tile")
local create_taglist = require("widget.taglist")
local create_tasklist = require("widget.tasklist")
local create_layout_box = require("widget.layout_box")
local create_volume_popup = require("widget.volume_popup")

-- Services
local get_multimedia_sync_service = require("services.multimedia_sync")
local get_date_service = require("services.date")
local get_volume_service = require("services.volume")
local get_audio_switch_service = require("services.audio_switch")
local get_memory_service = require("services.memory")
local get_packages_service = require("services.packages")
local get_trash_service = require("services.trash")
local get_plex_service = require("services.plex")
local get_spieven_service = require("services.spieven")
local get_shutdown_service = require("services.shutdown")
local get_tray_service = require("services.tray")
local get_rpi_led_service = require("services.rpi_led")
local get_repos_service = require("services.repos")
local get_system_usage_service = require("services.system_usage")
local get_disk_usage_service = require("services.disk_usage")



----------------------------------------------------------------------------------- Error handling
-- Check if awesome encountered an error during startup and fell back to
-- another config (This code will only ever execute for the fallback config)
if awesome.startup_errors then
    naughty.notify({ preset = naughty.config.presets.critical,
                     title = "Oops, there were errors during startup!",
                     text = awesome.startup_errors })
end

-- Handle runtime errors after startup
do
    local in_error = false
    awesome.connect_signal("debug::error", function (err)
        -- Make sure we don't go into an endless error loop
        if in_error then return end
        in_error = true

        naughty.notify({ preset = naughty.config.presets.critical,
                         title = "Oops, an error happened!",
                         text = tostring(err) })
        in_error = false
    end)
end



----------------------------------------------------------------------------------- Variable definitions
-- Read some handy env variables
terminal = os.getenv("TERMINAL_CMD")
user = os.getenv("USER")
editor = os.getenv("EDITOR") or "nano"
editor_cmd = terminal .. " -e " .. editor
pai_setup = os.getenv("PAI_SETUP_ROOT")
pai_setup_steps = pai_setup .. "/steps/linux/"
pai_setup_status_scripts = pai_setup_steps .. "gui/scripts_statusbar/"
button_action = os.getenv("BUTTON_ACTION")
button_terminate = os.getenv("BUTTON_TERMINATE")
button_info = os.getenv("BUTTON_INFO")
button_scroll_up = os.getenv("BUTTON_SCROLL_UP")
button_scroll_down = os.getenv("BUTTON_SCROLL_DOWN")

-- Modkey is windows key
modkey = "Mod4"
altkey = "Mod1"



----------------------------------------------------------------------------------- Theme setup
beautiful.init(gears.filesystem.get_xdg_config_home() .. "/awesome/theme.lua")
beautiful.font = "DejaVu Sans 15"
beautiful.wallpaper = gears.filesystem.get_xdg_config_home() .. "/PaiSetup/wallpaper"



----------------------------------------------------------------------------------- Client layouts
awful.layout.layouts = {
    awful.layout.suit.tile,
    -- awful.layout.suit.floating,
    -- awful.layout.suit.tile.left,
    -- awful.layout.suit.tile.bottom,
    awful.layout.suit.tile.top,
    awful.layout.suit.fair,
    awful.layout.suit.fair.horizontal,
    -- awful.layout.suit.spiral,
    -- awful.layout.suit.spiral.dwindle,
    -- awful.layout.suit.max,
    -- awful.layout.suit.max.fullscreen,
    -- awful.layout.suit.magnifier,
    awful.layout.suit.corner.nw,
    -- awful.layout.suit.corner.ne,
    -- awful.layout.suit.corner.sw,
    -- awful.layout.suit.corner.se,
}



----------------------------------------------------------------------------------- Top bar and home panel

-- Definition of custom tags
local tags = {
    web = "",
    code = "",
    general = "",
    draw = "",
    video = "",
    home = "",
}
local default_tag_index = 3

-- Preserve tags after restart
utils.enable_viewed_tag_preserving()

-- Re-set wallpaper when a screen's geometry changes (e.g. different resolution)
screen.connect_signal("property::geometry", utils.set_wallpaper)

-- Setup widgets for each screen
awful.screen.connect_for_each_screen(function(s)
    -- Wallpaper
    utils.set_wallpaper(s)

    -- Each screen has its own tag table.
    awful.tag({tags.web, tags.code, tags.general, tags.general, tags.general, tags.general, tags.draw, tags.video, tags.home }, s, awful.layout.layouts[1])
    for _, tag in pairs(s.tags) do
        tag.gap_single_client = false
    end

    -- Setup home panel
    local home_panel = HomePanel.new { screen = s, visible_tag = tags.home }
    home_panel:add_widget_to_grid(create_greeting_tile(home_panel, user),                              1, 1,   1, 2)
    home_panel:add_widget_to_grid(get_rpi_led_service():create_home_panel_widget(home_panel),          1, 3,   1, 1)
    home_panel:add_widget_to_grid(get_repos_service():create_home_panel_widget(home_panel),            2, 1,   4, 3)
    home_panel:add_widget_to_grid(get_system_usage_service():create_home_panel_widget(home_panel),     6, 1,   3, 3)
    home_panel:add_widget_to_grid(get_multimedia_sync_service():create_home_panel_widget(home_panel),  1, 4,   2, 1)
    home_panel:add_widget_to_grid(get_spieven_service():create_home_panel_widget(home_panel),          3, 4,   2, 1)
    home_panel:add_widget_to_grid(get_disk_usage_service():create_home_panel_widget(home_panel),       5, 4,   4, 1)

    -- Setup a popup for volume change
    create_volume_popup(s)

    -- Create the bar
    s.mywibox = awful.wibar({ position = "top", screen = s, })

    -- Add widgets to the bar
    s.mywibox:setup {
        layout = wibox.layout.align.horizontal,
        -- Left widgets
        widget_wrappers.bg(create_taglist(s, modkey), beautiful.bg_normal),

        -- Middle widget
        widget_wrappers.center(create_tasklist(s)),

        -- Right widgets
        {
            layout = wibox.layout.fixed.horizontal,
            spacing = beautiful.widgets_group_margin,
            widget_wrappers.grp({get_memory_service():create_statusbar_widget(s)}),
            widget_wrappers.grp({
                get_volume_service():create_statusbar_widget(s),
                get_audio_switch_service():create_statusbar_widget(s),
            }),
            widget_wrappers.grp({get_packages_service():create_statusbar_widget(s)}),
            widget_wrappers.grp({get_date_service():create_statusbar_widget(s)}),
            widget_wrappers.grp({
                get_plex_service():create_statusbar_widget(s),
                get_multimedia_sync_service():create_statusbar_widget(s),
                get_trash_service():create_statusbar_widget(s),
                get_tray_service():create_statusbar_widget(s),
                get_spieven_service():create_statusbar_widget(s),
                get_shutdown_service():create_statusbar_widget(s),
            }),
            create_layout_box(s),
        },
    }
end)



----------------------------------------------------------------------------------- Configure menubar
menubar.utils.terminal = terminal -- Set the terminal for applications that require it
menubar.geometry = awful.screen.focused().mywibox:geometry()
beautiful.menubar_border_width = awful.screen.focused().mywibox.border_width



----------------------------------------------------------------------------------- Key/button bindings and rules

function toggle_home_tag()
    local home_tag_screen = awful.screen.focused()
    local home_tag = HomePanel.get_home_tag(home_tag_screen)
    local current_tag = home_tag_screen.selected_tag

    if current_tag == home_tag then
        awful.tag.history.restore()
    else
        home_tag:view_only()
    end
end

-- Global keys - they work everywhere
globalkeys = gears.table.join(
    --------------------------- Tag switching
    awful.key({ modkey          }, "Left",  awful.tag.viewprev,                          {description = "view previous", group = "Tag switching"}),
    awful.key({ modkey          }, "Right", awful.tag.viewnext,                          {description = "view next",     group = "Tag switching"}),
    awful.key({ altkey          }, "Tab",   awful.tag.history.restore,                   {description = "go back",       group = "Tag switching"}),
    awful.key({ modkey          }, "Tab",   awful.tag.history.restore,                   {description = "go back",       group = "Tag switching"}),
    awful.key({ modkey          }, "d",     toggle_home_tag,                             {description = "view home tag", group = "Tag switching"}),

    ---------------------------- Per-tag
    gears.table.join(globalkeys, utils.get_per_tag_keys(modkey, "Per-tag")),

    --------------------------- Client switching
    awful.key({ modkey,         }, "a", function () awful.client.focus.byidx( 1) end, {description = "focus next by index",                group = "Client switching"}),
    awful.key({ modkey,         }, "s", function () awful.client.focus.byidx(-1) end, {description = "focus previous by index",            group = "Client switching"}),
    awful.key({ modkey, "Shift" }, "j", function () awful.client.swap.byidx(  1) end, {description = "swap with next client by index",     group = "Client switching"}),
    awful.key({ modkey, "Shift" }, "k", function () awful.client.swap.byidx( -1) end, {description = "swap with previous client by index", group = "Client switching"}),

    --------------------------- Screen switching
    awful.key({ modkey, "Control" }, "j", function () awful.screen.focus_relative( 1) end,  {description = "focus the next screen",     group = "Screen switching"}),
    awful.key({ modkey, "Control" }, "k", function () awful.screen.focus_relative(-1) end,  {description = "focus the previous screen", group = "Screen switching"}),

    --------------------------- Awesome WM control
    awful.key({ modkey,    "Shift" }, "h",         hotkeys_popup.show_help,                                    {description = "show help",           group = "AwesomeWM"}),
    awful.key({ modkey,    "Shift" }, "BackSpace", function () get_shutdown_service():toggle_popup()      end, {description = "show shutdown popup", group = "AwesomeWM"}),
    awful.key({ "Control", "Shift" }, "BackSpace", function () get_shutdown_service():toggle_popup()      end, {description = "show shutdown popup", group = "AwesomeWM"}),
    awful.key({ modkey             }, "z",         function () menubar.show()                             end, {description = "show the menubar",    group = "launcher"}),

    --------------------------- Layout control
    awful.key(           { modkey }, "c", unfloat_all_clients                                , {description = "unfloat all visible clients",  group = "layout"}),
    awful.key(           { modkey }, "l", function () awful.tag.incmwfact( 0.05)          end, {description = "increase master width factor", group = "layout"}),
    awful.key(           { modkey }, "h", function () awful.tag.incmwfact(-0.05)          end, {description = "decrease master width factor", group = "layout"}),
    utils.set_layout_key({ modkey }, "y", awful.layout.layouts[1]),
    utils.set_layout_key({ modkey }, "u", awful.layout.layouts[2]),
    utils.set_layout_key({ modkey }, "i", awful.layout.layouts[3]),
    utils.set_layout_key({ modkey }, "o", awful.layout.layouts[4]),
    utils.set_layout_key({ modkey }, "p", awful.layout.layouts[5]),
--  awful.key({ modkey, "Shift"   }, "h",     function () awful.tag.incnmaster( 1, nil, true) end, {description = "increase the number of master clients", group = "layout"}),
--  awful.key({ modkey, "Shift"   }, "l",     function () awful.tag.incnmaster(-1, nil, true) end, {description = "decrease the number of master clients", group = "layout"}),
--  awful.key({ modkey, "Control" }, "h",     function () awful.tag.incncol( 1, nil, true)    end, {description = "increase the number of columns", group = "layout"}),
--  awful.key({ modkey, "Control" }, "l",     function () awful.tag.incncol(-1, nil, true)    end, {description = "decrease the number of columns", group = "layout"}),
--  awful.key({ modkey,           }, "space", function () awful.layout.inc( 1)                end, {description = "select next", group = "layout"}),
--  awful.key({ modkey, "Shift"   }, "space", function () awful.layout.inc(-1)                end, {description = "select previous", group = "layout"}),

    --------------------------- App keybindings
    app_keybindings.get_keybindings(modkey)
)

-- Client keys and buttons - they work on a given client when it is focused. They do not work when there's no focused client.
clientkeys = gears.table.join(
    awful.key({ modkey          }, "f",        function (c) c.fullscreen = not c.fullscreen; c:raise() end, {description = "toggle fullscreen", group = "client"}),
    awful.key({ modkey, "Shift" }, "c",        function (c) c:kill()                                   end, {description = "close", group = "client"}),
    awful.key({ altkey          }, "F4",       function (c) c:kill()                                   end, {description = "close", group = "client"}),
    awful.key({ modkey          }, "Return",   function (c) c:swap(awful.client.getmaster())           end, {description = "move to master", group = "client"}),
    awful.key({ modkey          }, "KP_Enter", function (c) c:swap(awful.client.getmaster())           end, {description = "move to master", group = "client"}),
    awful.key({ modkey, "Shift" }, "a",        function (c) c:swap(awful.client.getmaster())           end, {description = "move to master", group = "client"})
)
clientbuttons = gears.table.join(
    awful.button({ }, 1, function (c)
        if not c.is_home_panel then
            c:emit_signal("request::activate", "mouse_click", {raise = true})
        end
    end),
    awful.button({ modkey }, 1, function (c)
        if not c.is_home_panel then
            c:emit_signal("request::activate", "mouse_click", {raise = true})
            c.floating = true
            c.maximized = false
            awful.mouse.client.move(c)
        end
    end),
    awful.button({ modkey }, 2, function (c)
        if not c.is_home_panel then
            c:emit_signal("request::activate", "mouse_click", {raise = true})
            c.floating = false
            c.maximized = false
        end
    end),
    awful.button({ modkey }, 3, function (c)
        if not c.is_home_panel then
            c:emit_signal("request::activate", "mouse_click", {raise = true})
            awful.mouse.client.resize(c)
        end
    end)
)

-- Setup all the rules
root.keys(globalkeys)
awful.rules.rules = gears.table.join(
    {
        rules_utils.get_non_fullscreen_clients_rule(),
        rules_utils.get_default_rule(clientkeys, clientbuttons),
        rules_utils.get_floating_clients_rule(),
        rules_utils.get_non_floating_clients_rule(),
    },
    rules_utils.get_no_border_rules(),
    rules_utils.get_tag_mappings_rules(tags),
    rules_utils.get_window_params_rules(),
    awful.rules.rules
)



----------------------------------------------------------------------------------- Client signals (callbacks)

client.connect_signal("tagged", function (client, tag)
    -- Do not left moving clients to home panel tag. We need additional "client.managed" check,
    -- because when home panel clients (i.e. cava) are created, this signal is called before
    -- setting is_home_panel=True, so we have no way to check it.
    if tag.is_home and client.managed and not client.is_home_panel then
        local default_tag = client.screen.tags[default_tag_index]
        client:move_to_tag(default_tag)
    end
end)

client.connect_signal("manage", function (client)
    -- Prevent clients from being unreachable after screen count changes.
    if awesome.startup
      and not client.size_hints.user_position
      and not client.size_hints.program_position then
        awful.placement.no_offscreen(client)
    end

    -- Do not let creating new clients on home panel tag
    if client.first_tag.is_home and not client.is_home_panel then
        local default_tag = client.screen.tags[default_tag_index]
        client:move_to_tag(default_tag)
    end
    client.managed = true -- custom field, not a part of AwesomeWM
end)

-- Enable sloppy focus, so that focus follows mouse.
client.connect_signal("mouse::enter", function(c)
    c:emit_signal("request::activate", "mouse_enter", {raise = false})
end)

client.connect_signal("focus",   function(c) c.border_color = beautiful.border_focus  end)
client.connect_signal("unfocus", function(c) c.border_color = beautiful.border_normal end)
