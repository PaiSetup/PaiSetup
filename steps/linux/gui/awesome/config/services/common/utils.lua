local wibox = require("wibox")
local awful = require("awful")
local gears = require("gears")
local lgi = require("lgi")
local beautiful = require("beautiful")
local widget_wrappers = require("widget.wrappers")
local markup_utils = require("utils.markup")
local dpi = require("beautiful.xresources").apply_dpi

-- The home panel is a grid layout. This constant represent the size of one cell in the layout.
-- All font sizes, margins, spacings, paddings, widget sizes should be some multiple of this value
local tile_size = dpi(200)

local function wrap_caption(caption, bg)
    -- Helper function to wrap text boxes with a couple of containers to make them look prettier
    caption.valign = 'bottom'
    caption = widget_wrappers.margin(caption, tile_size * 0.023)
    caption = widget_wrappers.bg(caption, bg)
    caption = wibox.widget(caption)
    return caption
end

local function create_spinner(size)
    local angle = 0
    local running = false
    local w = wibox.widget.base.make_widget()

    function w:fit(_, _, _) return size, size end

    function w:draw(_, cr, width, height)
        if not running then return end
        local r = size / 2 - 2            -- fixed radius, not width/height
        cr:translate(width / 2, height / 2)  -- center in whatever area we got
        cr:rotate(angle)
        cr:set_line_width(2)
        cr:set_line_cap(lgi.cairo.LineCap.ROUND)
        cr:set_source(gears.color(beautiful.color_theme))
        cr:arc(0, 0, r, 0, math.pi * 1.5)
        cr:stroke()
    end

    local timer = gears.timer {
        timeout = 1 / 30,
        callback = function()
            angle = (angle + 0.25) % (2 * math.pi)
            w:emit_signal("widget::redraw_needed")
        end,
    }

    function w:start() running = true;  timer:start() end
    function w:stop()
        running = false
        timer:stop()
        w:emit_signal("widget::redraw_needed")  -- clear the last frame
    end

    return w
end

local function is_home_panel_visible(s)
    local tag = s.selected_tag
    return tag ~= nil and tag.is_home == true
end

local function track_statusbar_visibility(service, bar_screen)
    -- Statusbar is always visible, so its widget counts as visible until its screen is removed
    service:inc_visibility()
    screen.connect_signal("removed", function(s)
        if s == bar_screen then
            service:dec_visibility()
        end
    end)
end

local function track_home_panel_visibility(service, panel_screen)
    -- Reports visibility of the home panel to the service, so it doesn't run its command while nobody can see it
    local is_counted_visible = false
    local function set_counted_visible(value)
        if value == is_counted_visible then return end
        is_counted_visible = value
        if value then
            service:inc_visibility()
        else
            service:dec_visibility()
        end
    end
    panel_screen:connect_signal("tag::history::update", function()
        set_counted_visible(is_home_panel_visible(panel_screen))
    end)
    screen.connect_signal("removed", function(s)
        if s == panel_screen then
            set_counted_visible(false)
        end
    end)
    set_counted_visible(is_home_panel_visible(panel_screen))
end

local function create_statusbar_widget(args)
    -- Creates a statusbar widget displaying data of a service as short text. Right click shows a notification with
    -- details, like statusbar scripts do. Middle click refreshes the service and notifies when it's done. The widget
    -- supports alternating foreground colors of widget_wrappers.grp().
    -- Parameters (fields of args):
    --  service (Service) - service providing the data
    --  screen (screen) - screen of the statusbar
    --  get_text (func) - function without parameters returning the text to display, usually a single icon. Service's
    --                    data may be nil
    --  get_info (func) - function taking a show(text) callback, which it calls with text of the notification, either
    --                    right away or asynchronously. Service's data is never nil when it's called. Service's friendly
    --                    name is the title. Optional
    --  on_right_click (func) - function without parameters called on right click instead of showing get_info. For
    --                          widgets which show their info by other means, e.g. statusbar scripts. Optional
    --  on_left_click (func) - function without parameters called on left click. Optional
    --  on_scroll_up (func) - function without parameters called on scrolling up. Optional
    --  on_scroll_down (func) - function without parameters called on scrolling down. Optional

    local service = args.service
    local widget = wibox.widget.textbox()
    widget.my_foreground = "#FF0000" -- custom fields, not a part of AwesomeWM
    widget.my_notify_on_finish = false -- set by middle click, so we notify when the refresh is done

    function widget:refresh()
        local text = gears.string.xml_escape(args.get_text())
        self.markup = markup_utils.wrap_span(text, self.my_foreground, nil)
    end

    function widget:setup_my_foreground(foreground)
        self.my_foreground = foreground
        self:refresh()
    end

    -- Connect to the service. Callbacks are connected weakly, so they're stored in the widget to keep them alive
    -- exactly as long as the widget is.
    widget.my_service_callbacks = {
        service_data_updated = function()
            widget:refresh()
            if widget.my_notify_on_finish then
                widget.my_notify_on_finish = false
                awful.spawn({ "notify-send", service.friendly_name, "State refreshed" })
            end
        end,
    }
    for signal, callback in pairs(widget.my_service_callbacks) do
        service:weak_connect_signal(signal, callback)
    end
    track_statusbar_visibility(service, args.screen)

    local on_right_click = args.on_right_click
    if on_right_click == nil and args.get_info ~= nil then
        on_right_click = function()
            local function show(text)
                awful.spawn({ "notify-send", service.friendly_name, text })
            end
            if service.data == nil then
                show("No data gathered yet")
            else
                args.get_info(show)
            end
        end
    end

    local buttons = awful.button({}, 2, function()
        widget.my_notify_on_finish = true
        service:refresh()
    end)
    local optional_callbacks = {
        [1] = args.on_left_click,
        [3] = on_right_click,
        [4] = args.on_scroll_up,
        [5] = args.on_scroll_down,
    }
    for button, callback in pairs(optional_callbacks) do -- nil callbacks aren't iterated
        buttons = gears.table.join(buttons, awful.button({}, button, callback))
    end
    widget:buttons(buttons)

    widget:refresh()
    return widget
end

local function create_hidden_statusbar_widget()
    -- Creates an invisible statusbar widget, for services which have nothing to show on a given screen
    local widget = wibox.widget.textbox()
    widget.visible = false
    function widget:setup_my_foreground(foreground) end -- called by widget_wrappers.grp()
    return widget
end

local function create_statusbar_script_widget(args)
    -- Creates a statusbar widget for a service wrapping a statusbar script from gui/scripts_statusbar. Such a script
    -- prints the text to display and, when called with a mouse button number as its argument, performs an action for
    -- that button first (e.g. shows info with notify-send, opens an app). Button numbers match BUTTON_* environment
    -- variables the scripts compare against. After the script handles a button, the service is refreshed, except for
    -- right click, which only shows info and doesn't change anything.
    -- Parameters (fields of args):
    --  service (Service) - service running the script without arguments and keeping its raw output as data
    --  screen (screen) - screen of the statusbar
    --  script (string) - path to the script
    --  buttons (table) - mouse buttons the script handles. Supported: 1 (left), 3 (right), 4 (scroll up), 5 (scroll down)
    --  on_click_finished (func) - function without parameters called after the script handled a button other than
    --                             right click. Optional
    local service = args.service

    local handlers = {}
    for _, button in ipairs(args.buttons) do
        handlers[button] = function()
            awful.spawn.easy_async_with_shell(args.script .. " " .. button, function()
                if button == 3 then
                    return -- right click only shows info
                end
                service:refresh()
                if args.on_click_finished ~= nil then
                    args.on_click_finished()
                end
            end)
        end
    end

    return create_statusbar_widget {
        service = service,
        screen = args.screen,
        get_text = function() return service.data or "?" end, -- "?" until the script prints something
        on_left_click = handlers[1],
        on_right_click = handlers[3],
        on_scroll_up = handlers[4],
        on_scroll_down = handlers[5],
    }
end

local function create_home_panel_rows_widget(args)
    -- Creates a home panel tile displaying data of a service. Service's data must be an array; each element
    -- populates one row of a layout. The function does not know how to create and populate the rows, but uses
    -- callbacks specified by the caller. Clicking the tile refreshes the service.
    -- Parameters (fields of args):
    --  service (Service) - service providing the data
    --  screen (screen) - screen of the home panel; the service is told whether the panel is visible
    --  create_row (func) - function without parameter returning a widget
    --  update_row (func) - function taking a widget (result of create_row) and an element of the array
    --  empty_results_widget (widget) - used whenever the array is empty. Not used when service's data is nil (invalid). Optional
    --  horizontal_layout (bool) - lay rows out left to right instead of top to bottom
    --  center_vertically (bool) - whether the content should be centered on the vertical axis
    --  center_horizontally (bool) - whether the content should be centered on the horizontal axis
    --  scroll (bool) - whether the rows should be scrollable if there are too many to fit. Scrolls along the layout direction

    local service = args.service
    local layout_type = args.horizontal_layout and wibox.layout.fixed.horizontal or wibox.layout.fixed.vertical

    local rows_widget = layout_type()
    rows_widget.spacing = tile_size * 0.03
    rows_widget.myrows = {} -- my custom field, not a part of AwesomeWM

    local empty_results_widget = args.empty_results_widget
    local content_widget = rows_widget
    if empty_results_widget ~= nil then
        empty_results_widget.visible = false
        content_widget = wibox.widget {
            layout = layout_type,
            content_widget,
            empty_results_widget
        }
    end
    if args.scroll then
        local scroll_widget = wibox.widget {
            layout = args.horizontal_layout and wibox.container.scroll.horizontal or wibox.container.scroll.vertical,
            step_function = wibox.container.scroll.step_functions.waiting_nonlinear_back_and_forth,
            speed = 100,
            content_widget
        }
        scroll_widget:connect_signal("mouse::enter", function() scroll_widget:pause() end)
        scroll_widget:connect_signal("mouse::leave", function() scroll_widget:continue() end)
        content_widget = scroll_widget
    end
    if args.center_vertically or args.center_horizontally then
        content_widget = wibox.widget {
            content_widget,
            halign = "center",
            valign = "center",
            content_fill_horizontal = not args.center_horizontally,
            content_fill_vertical   = not args.center_vertically,
            widget = wibox.container.place,
        }
    end

    -- Prepare bottom widget: a spinner showed when the command is running
    local spinner_duration_widget = wibox.widget {
        widget = wibox.widget.textbox,
        text = " ",
    }
    spinner_duration_widget.my_update_timer = gears.timer {
        timeout   = 0.2,
        callback  = function() spinner_duration_widget:refresh_duration() end,
    }
    function spinner_duration_widget:start(start_time)
        self.my_start_time = start_time
        self:refresh_duration()
        self.my_update_timer:start()
    end
    function spinner_duration_widget:refresh_duration()
        -- Measured from the service's start time, so all widgets of the service show the same duration
        local seconds = (lgi.GLib.get_monotonic_time() - self.my_start_time) / 1e6
        self.text = string.format("%.1fs", seconds)
    end
    function spinner_duration_widget:stop()
        self.my_update_timer:stop()
        self.text = " "
    end
    local spinner_widget = create_spinner(20)
    local bottom_widget = wibox.widget {
        widget = wibox.container.place,
        halign = "right",
        {
            spinner_duration_widget,
            spinner_widget,
            layout = wibox.layout.fixed.horizontal,
            spacing = tile_size * 0.04,
        },
    }

    -- Prepare the final widget. Content widget takes majority of vertical space, and bottom widget is fitted at the bottom.
    local out_widget = wibox.widget {
        nil,
        content_widget,
        bottom_widget,
        layout = wibox.layout.align.vertical,
    }

    local function update()
        -- Invalid data (nil) clears all rows
        local items = service.data or {}
        if empty_results_widget ~= nil then
            empty_results_widget.visible = service.data ~= nil and #items == 0
        end

        -- Iterate over objects of the array, creating rows as needed
        for item_index, item in ipairs(items) do
            local row = rows_widget.myrows[item_index]
            if row == nil then
                row = args.create_row()
                rows_widget:add(row)
                table.insert(rows_widget.myrows, row)
            end
            args.update_row(row, item)
        end

        -- Delete rows that are no longer needed
        for i = #rows_widget.myrows, #items + 1, -1 do
            table.remove(rows_widget.myrows, i)
            rows_widget:remove(i)
        end
    end

    local function start_spinner(start_time)
        spinner_widget:start()
        spinner_duration_widget:start(start_time)
    end

    local function stop_spinner()
        spinner_duration_widget:stop()
        spinner_widget:stop()
    end

    -- Connect to the service. Callbacks are connected weakly, so they're stored in the widget to keep them alive
    -- exactly as long as the widget is.
    out_widget.my_service_callbacks = { -- my custom field, not a part of AwesomeWM
        service_command_started  = function(_, start_time) start_spinner(start_time) end,
        service_command_finished = function() stop_spinner() end,
        service_data_updated     = function() update() end,
    }
    for signal, callback in pairs(out_widget.my_service_callbacks) do
        service:weak_connect_signal(signal, callback)
    end

    -- The service may have been running before this widget was created. The service doesn't store when its command
    -- started, so in that case the duration is measured from now.
    update()
    if service.is_running then
        start_spinner(lgi.GLib.get_monotonic_time())
    end

    track_home_panel_visibility(service, args.screen)

    local function refresh_service()
        service:refresh()
    end
    out_widget:buttons(gears.table.join(
        awful.button({}, 1, refresh_service),
        awful.button({}, 3, refresh_service)
    ))

    return out_widget
end

return {
    tile_size = tile_size,
    wrap_caption = wrap_caption,
    create_spinner = create_spinner,
    is_home_panel_visible = is_home_panel_visible,
    track_home_panel_visibility = track_home_panel_visibility,
    create_statusbar_widget = create_statusbar_widget,
    create_statusbar_script_widget = create_statusbar_script_widget,
    create_hidden_statusbar_widget = create_hidden_statusbar_widget,
    create_home_panel_rows_widget = create_home_panel_rows_widget,
}
