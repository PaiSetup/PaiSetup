-- Test harness for the AwesomeWM config, used by awesome_tests.py. AwesomeWM is started with "awesome -c harness.lua",
-- so this file runs first. It prepares the test environment and then loads the real rc.lua, which stays unmodified.
-- The harness is the same for all tests. Per-test parameters are read from params.json in the test directory.
--
-- Tests control the running instance with awesome-client, by calling functions of the global T table. Results are
-- returned as JSON. Lines written to harness.log in the test directory:
--    STARTUP         - AwesomeWM has finished starting, including handlers of the startup signal
--    ERROR: <text>   - a Lua error occurred; tests fail if there are any
local test_dir = os.getenv("PAI_TEST_DIR")
local config_dir = os.getenv("PAI_TEST_CONFIG_DIR")
package.path = config_dir .. "/?.lua;" .. config_dir .. "/?/init.lua;" .. package.path

local json = require("utils.json")

local function log(line)
    local file = io.open(test_dir .. "/harness.log", "a")
    file:write(line .. "\n")
    file:close()
end
awesome.connect_signal("debug::error", function(err) log("ERROR: " .. tostring(err)) end)

local function read_file(path)
    local file = io.open(path, "r")
    if not file then
        return nil
    end
    local content = file:read("a")
    file:close()
    return content
end

local params = json.decode(read_file(test_dir .. "/params.json"))



----------------------------------------------------------------------------------- Inspecting state files
-- ScreenState deletes its file right after loading it, so keep a copy for the tests to inspect
do
    local content = read_file("/tmp/awesomewm-screen-state" .. os.getenv("DISPLAY") .. ".json")
    if content ~= nil then
        local file = io.open(test_dir .. "/loaded_screen_state.json", "w")
        file:write(content)
        file:close()
    end
end



----------------------------------------------------------------------------------- Leak tracking
-- Things which could leak are tracked before rc.lua runs, so T.leak_counts() can report them. Tracked objects are
-- kept in weak tables, so tracking doesn't keep them alive.

-- Callbacks connected to signals of global classes. These are never collected, so whatever they reference is kept
-- alive until they're disconnected.
local signal_connections = {} -- class name -> signal name -> callback -> number of connections
for class_name, class in pairs({ awesome = awesome, screen = screen, client = client, tag = tag }) do
    local connections = {}
    signal_connections[class_name] = connections
    local connect, disconnect = class.connect_signal, class.disconnect_signal
    class.connect_signal = function(signal, callback)
        connections[signal] = connections[signal] or {}
        connections[signal][callback] = (connections[signal][callback] or 0) + 1
        return connect(signal, callback)
    end
    class.disconnect_signal = function(signal, callback)
        local count = connections[signal] and connections[signal][callback]
        if count ~= nil then
            connections[signal][callback] = count > 1 and count - 1 or nil
        end
        return disconnect(signal, callback)
    end
end

-- Started timers are referenced by GLib, so they're never collected and their callbacks keep running
local timers = setmetatable({}, { __mode = "k" })
do
    local gears_timer = require("gears.timer")
    local start = gears_timer.start
    gears_timer.start = function(self)
        timers[self] = true
        return start(self)
    end
end

-- Services are singletons, their signals have weakly connected callbacks of widgets of all screens
local services = setmetatable({}, { __mode = "k" })
do
    local Service = require("services.common.service")
    local new = Service.new
    Service.new = function(args)
        local service = new(args)
        services[service] = true
        return service
    end
end

-- All screens ever added, to check removed ones are collected
local screens = setmetatable({}, { __mode = "k" })
screen.connect_signal("added", function(s) screens[s] = true end)
for s in screen do
    screens[s] = true
end



----------------------------------------------------------------------------------- Stubbing services
-- Replace services with side effects or slow commands with DummyService. Service modules return a getter function of
-- a singleton, so the stub creates its DummyService once as well. Services can also have their command replaced, which
-- keeps their real widgets.
do
    local DummyService = require("services.common.dummy_service")
    for _, module_name in ipairs(params.stub_services) do
        local service = nil
        package.loaded[module_name] = function()
            service = service or DummyService.new()
            return service
        end
    end
    for module_name, command in pairs(params.service_commands) do
        local get_service = require(module_name)
        package.loaded[module_name] = function()
            local service = get_service()
            service.command = command -- services run commands only when visible, so it's replaced before the first run
            return service
        end
    end
end



----------------------------------------------------------------------------------- Fake screens
-- Xephyr has one output only, so additional screens are fake ones. They have no outputs, so ScreenState can't get
-- their names from RandR. The name is set before AwesomeWM emits the added signal, so it's ready for rc.lua.
local pending_screen_name = nil
screen.connect_signal("added", function(s)
    if pending_screen_name ~= nil then
        s.my_output_name = pending_screen_name -- custom field, see ScreenState
        pending_screen_name = nil
    end
end)

local function add_fake_screen(args)
    pending_screen_name = args.name
    screen.fake_add(args.x, args.y, args.width, args.height)
end

for _, args in ipairs(params.fake_screens) do
    add_fake_screen(args)
end



----------------------------------------------------------------------------------- Test API
T = {}

local function find_screen(name)
    for s in screen do
        if s.my_output_name == name then
            return s
        end
    end
    error("No screen named " .. tostring(name))
end

local function find_client(class)
    for _, c in ipairs(client.get()) do
        if c.class == class then
            return c
        end
    end
    error("No client of class " .. tostring(class))
end

local function get_tag_indices(tags)
    local indices = {}
    for _, t in ipairs(tags) do
        table.insert(indices, t.index)
    end
    return indices
end

function T.call(func)
    -- Runs func and returns {ok, result} or {ok, error} as JSON, so errors don't get lost in awesome-client output
    local ok, result = pcall(func)
    local encoded_ok, encoded = pcall(json.encode, { ok = ok, result = result })
    if not encoded_ok then
        return json.encode({ ok = false, result = "Cannot encode result to JSON: " .. tostring(encoded) })
    end
    return encoded
end

function T.screens()
    local result = {}
    for s in screen do
        local g = s.geometry
        table.insert(result, {
            name = s.my_output_name,
            index = s.index,
            geometry = { x = g.x, y = g.y, width = g.width, height = g.height },
            selected_tag = s.selected_tag and s.selected_tag.index,
        })
    end
    return result
end

function T.clients()
    local result = {}
    for _, c in ipairs(client.get()) do
        local g = c:geometry()
        local placement = c.my_saved_placement
        table.insert(result, {
            class = c.class,
            window = c.window,
            screen = c.screen.my_output_name,
            tags = get_tag_indices(c:tags()),
            floating = c.floating,
            sticky = c.sticky,
            is_home_panel = c.is_home_panel == true,
            geometry = { x = g.x, y = g.y, width = g.width, height = g.height },
            saved_placement = placement and { output = placement.output, tag_indices = placement.tag_indices },
        })
    end
    return result
end

function T.add_screen(name, x, y, width, height)
    add_fake_screen { name = name, x = x, y = y, width = width, height = height }
end

function T.remove_screen(name)
    find_screen(name):fake_remove()
end

function T.place(class, screen_name, tag_indices)
    -- Moves a client to tags of a screen, like the user would do
    local s = find_screen(screen_name)
    local tags = {}
    for _, index in ipairs(tag_indices) do
        table.insert(tags, s.tags[index])
    end
    local c = find_client(class)
    c:move_to_screen(s)
    c:tags(tags)
end

function T.select_tag(screen_name, index)
    find_screen(screen_name).tags[index]:view_only()
end

function T.select_no_tag(screen_name)
    require("awful").tag.viewnone(find_screen(screen_name))
end

function T.leak_counts()
    -- Collects garbage and returns counts of things which could leak. They should stay the same after any sequence of
    -- actions which ends in the same state, e.g. after unplugging and replugging a screen.
    for _ = 1, 4 do
        collectgarbage("collect")
    end

    local counts = {
        screens = screen.instances(),
        tags = tag.instances(),
        drawins = drawin.instances(),
        clients = client.instances(),
        buttons = button.instances(),
        keys = key.instances(),
        memory_kb = collectgarbage("count"),
        removed_screens = 0,
        running_timers = 0,
        service_receivers = 0,
        signal_connections = {},
    }
    for s in pairs(screens) do
        if not s.valid then
            counts.removed_screens = counts.removed_screens + 1
        end
    end
    for t in pairs(timers) do
        if t.started then
            counts.running_timers = counts.running_timers + 1
        end
    end
    for service in pairs(services) do
        for _, signal in pairs(service._signals) do
            for _ in pairs(signal.weak) do
                counts.service_receivers = counts.service_receivers + 1
            end
        end
    end
    for class_name, connections in pairs(signal_connections) do
        local count = 0
        for _, callbacks in pairs(connections) do
            for _, n in pairs(callbacks) do
                count = count + n
            end
        end
        counts.signal_connections[class_name] = count
    end
    return counts
end

function T.service_visibility()
    -- Returns visibility refcounts of services keyed by their names. Stubbed services are skipped, they never count.
    local result = {}
    for service in pairs(services) do
        if service.friendly_name ~= "Dummy" then
            result[service.friendly_name] = service.visibility_refcount
        end
    end
    return result
end

function T.home_panel_pids()
    -- Returns pids of home panel clients (cava) keyed by names of their screens
    local result = {}
    for _, c in ipairs(client.get()) do
        if c.is_home_panel then
            result[c.screen.my_output_name] = c.pid
        end
    end
    return result
end

function T.tray()
    -- Returns state of the tray: whether its popup is open and names of screens with a visible statusbar widget
    local tray = require("services.tray")()
    local result = { is_open = tray.is_open, primary = screen.primary.my_output_name, visible_widget_screens = {} }
    for s, widget in pairs(tray.statusbar_widgets) do
        if widget.visible then
            table.insert(result.visible_widget_screens, s.my_output_name)
        end
    end
    return result
end

function T.client(class)
    return find_client(class)
end

function T.screen(name)
    return find_screen(name)
end



----------------------------------------------------------------------------------- Load the real config
local ok, err = pcall(dofile, config_dir .. "/rc.lua")
if not ok then
    log("ERROR: rc.lua failed to load: " .. tostring(err))
    error(err)
end
awesome.connect_signal("startup", function() log("STARTUP") end)
