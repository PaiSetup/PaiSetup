local gears = require("gears")
local beautiful = require("beautiful")
local awful = require("awful")
local cairo = require("lgi").cairo

local function set_wallpaper(s)
    -- Wallpaper
    if beautiful.wallpaper then
        local wallpaper = beautiful.wallpaper
        if type(wallpaper) == "function" then
            wallpaper = wallpaper(s)
        end

        gears.wallpaper.maximized(wallpaper, s, true)
    end
end

local function on_screen_removed(s, callback)
    -- Calls callback(s) once, when screen s is removed. Used to clean up things tied to a screen.
    local function handler(removed_screen)
        if removed_screen == s then
            screen.disconnect_signal("removed", handler)
            callback(s)
        end
    end
    screen.connect_signal("removed", handler)
end

local function connect_signal_for_screen(s, target, signal, callback)
    -- Connects callback to a signal of a global object (awesome, client, screen, tag) for as long as screen s exists.
    -- Global signals are never collected, so without disconnecting, everything the callback references would be kept
    -- alive after the screen is removed. The callback may still be disconnected earlier with target.disconnect_signal().
    target.connect_signal(signal, callback)
    on_screen_removed(s, function() target.disconnect_signal(signal, callback) end)
end

local function fix_screen_removal_leaks()
    -- AwesomeWM keeps removed screens and their tags alive. Without the fixes, every disconnected screen would stay in
    -- memory with its tags, bars, panels and widgets.

    -- Tag history of each screen is kept in a table keyed by the screen, which is never cleared. A screen gets there at
    -- startup and whenever its tags are switched. Make the table weak-keyed, so removed screens can be collected. The
    -- table is private to awful.tag, so it's reached through an upvalue of a function using it. If it's not found,
    -- nothing is done and the leak tests of the awesome step tell whether the screens still leak.
    local i = 1
    while true do
        local name, data = debug.getupvalue(awful.tag.history.update, i)
        if name == nil then
            break
        end
        if name == "data" and type(data) == "table" and type(data.history) == "table" then
            setmetatable(data.history, { __mode = "k" })
            break
        end
        i = i + 1
    end

    -- Deleting a tag moves only clients without other tags elsewhere. Clients with multiple tags stay attached to the
    -- deleted tag, which keeps it alive. Setting tags of a client doesn't detach them either, because it only affects
    -- active tags, so detach them when the tag is deactivated.
    tag.connect_signal("property::activated", function(t)
        if not t.activated then
            t:clients({})
        end
    end)
end

local function move_off_removed_screens(w)
    -- A wibox remembers the screen it was assigned to, even after the screen is removed, which keeps the removed screen
    -- alive. Wiboxes of a screen are collected together with it, but global ones (e.g. a popup shown on the primary
    -- screen) live forever, so move them to the primary screen. It's done after the removal, when it's valid.
    screen.connect_signal("removed", function()
        gears.timer.delayed_call(function() w.screen = screen.primary end)
    end)
end

local function taglist_square_top_rect(color)
    local img = cairo.ImageSurface(cairo.Format.ARGB32, 50, 3)
    local cr = cairo.Context(img)
    cr:set_source(gears.color(color))
    cr:paint()
    return img
end

local function get_per_tag_keys(modkey, group)
    local function select_only_tag(i)
        local screen = awful.screen.focused()
        local tag = screen.tags[i]
        if tag then
            tag:view_only()
        end
    end
    local function toggle_select_tag(i)
        local screen = awful.screen.focused()
        local tag = screen.tags[i]
        if tag then
            awful.tag.viewtoggle(tag)
        end
    end
    local function move_client_to_tag(i)
        if client.focus then
            local tag = client.focus.screen.tags[i]
            if tag then
                client.focus:move_to_tag(tag)
            end
        end
    end

    keys = {}
    local function add_binds(key, i)
        keys = gears.table.join(keys,
            awful.key({ modkey }, key, function() select_only_tag(i) end,              {description = "View tag", group = group}),
            awful.key({ modkey, "Control" }, key, function() toggle_select_tag(i) end, {description = "Toggle tag", group = group}),
            awful.key({ modkey, "Shift" }, key, function() move_client_to_tag(i) end,  {description = "Move focused client to tag", group = group})
        )
    end

    add_binds("#10", 1)
    add_binds("#11", 2)
    add_binds("#12", 3)
    add_binds("#13", 4)
    add_binds("#14", 5)
    add_binds("#15", 6)
    add_binds("#16", 7)
    add_binds("#17", 8)
    add_binds("q", 5)
    add_binds("w", 6)
    add_binds("e", 7)
    add_binds("r", 8)

    return keys
end

function set_layout_key(mods, key, layout)
    return awful.key(mods, key, function () awful.layout.set(layout) end, {description = "set " .. layout.name .. " for the current tag", group = "layout"})
end

function spawn_terminal_from_thunar()
    command = "$PAI_SETUP_ROOT/steps/linux/gui/scripts/get_thunar_cwd.sh"
    awful.spawn.easy_async_with_shell(command, function(stdout, stderr, exitreason, exitcode)
        if exitcode == 0 then
            stdout = stdout:gsub("%s+$", "")
            terminal_command = "sh -c 'cd \"" .. stdout .. "\" ; $TERMINAL'"
        else
            terminal_command = "$TERMINAL"
        end
        awful.spawn.with_shell(terminal_command)
    end)
end

function switch_to_empty_tag()
    local screen = awful.screen.focused()
    for _, t in ipairs(screen.tags) do
        if #t:clients() == 0 then
            t:view_only()
            return
        end
    end
end

function switch_to_fairv()
    local tag = awful.screen.focused().selected_tag
    if tag then
        tag.layout = awful.layout.suit.fair
    end
end

function unfloat_all_clients(tag)
    if tag == nil then
        local screen = awful.screen.focused()
        tags = screen.selected_tags
    else
        tags = { tag }
    end

    for _, tag in pairs(tags) do
        for _, client in pairs(tag:clients()) do
            client.floating = false
        end
    end
end

return {
    set_wallpaper = set_wallpaper,
    on_screen_removed = on_screen_removed,
    connect_signal_for_screen = connect_signal_for_screen,
    fix_screen_removal_leaks = fix_screen_removal_leaks,
    move_off_removed_screens = move_off_removed_screens,
    taglist_square_top_rect = taglist_square_top_rect,
    get_per_tag_keys = get_per_tag_keys,
    set_layout_key = set_layout_key,
    spawn_terminal_from_thunar = spawn_terminal_from_thunar,
    switch_to_empty_tag = switch_to_empty_tag,
    switch_to_fairv = switch_to_fairv,
    unfloat_all_clients = unfloat_all_clients,
}
