local gears = require("gears")
local awful = require("awful")
local lgi = require("lgi")
local naughty = require("naughty")
local json = require("utils.json")

----------------------------------------------------------------------------------- Basic Service class definition
-- Base class for services. A service periodically runs a command and broadcasts its parsed output to any number
-- of widgets. This design allows decoupling data querying from UI, which may be duplicated (e.g. multiple status
-- bars or status bar + home panel).
--
-- Services emit signals to notify widgets of various events, so they can update GUI in response to it. Widgets should
-- use weak_connect_signal(), so the service doesn't keep them alive after they are gone. Signals by Service emitted:
--    service_command_started  - an asynchronous command has been launched. Widgets can handle it to display loading animation.
--    service_command_finished - an asynchronous command has finished.
--    service_data_updated     - service's data field has been updated. Widgets should handle it to display the data.
--
-- A command can be a shell command (string) or a Lua function returning the output. Shell commands run
-- asynchronously and emit all three signals. Functions run synchronously and only emit service_data_updated.
--
-- Services track visibility of their widgets and run their command only while at least one of the widgets is
-- visible. Widgets report becoming visible and hidden with inc_visibility() and dec_visibility().
local Service = {}

function Service.derive(args)
    local class = setmetatable({}, { __index = Service })
    class.parse_output = args.parse_output
    return class
end

function Service.new(args)
    local command_type = type(args.command)
    local self = gears.object { class = args.class }
    self.friendly_name = args.friendly_name
    self.command = args.command
    self.data = nil -- result of the last run, nil until there is one or if the output was invalid
    self.is_running = false
    self.is_stale = true -- set when the command should have run, but no widget was visible
    self.visibility_refcount = 0

    self.timer = gears.timer {
        timeout   = args.interval,
        call_now  = true,
        autostart = true,
        callback  = function() self:refresh() end,
    }

    if args.global_refresh_signal ~= nil then
        awesome.connect_signal(args.global_refresh_signal, function() self:refresh() end)
    end

    return self
end



----------------------------------------------------------------------------------- Main function, not run directly by clients
local function run(self)
    -- Guard against concurrent runs in case a command lasts longer then the interval or if external caller forces a refresh.
    if self.is_running then return end
    self.is_running = true

    -- Clear stale state in case the timer fired while widget was invisible.
    self.is_stale = false

    if type(self.command) == "function" then
        -- Synchronously execute a lua function.
        self.data = self:parse_output(self.command())
        self.is_running = false
        self:emit_signal("service_data_updated")
    else
        -- Set state for widgets that display loading UI. Notify that command started and pass the time.
        self:emit_signal("service_command_started", lgi.GLib.get_monotonic_time())

        -- Asynchronously execute a command as a separate process.
        awful.spawn.easy_async_with_shell(self.command, function(stdout)
            self.is_running = false

            self.data = self:parse_output(stdout)
            self:emit_signal("service_command_finished")
            self:emit_signal("service_data_updated")
        end)
    end
end



----------------------------------------------------------------------------------- Methods

function Service:refresh()
    if self.visibility_refcount > 0 then
        self.timer:again()
        run(self)
    else
        -- Nobody would see the result. Remember it, so the command runs once a widget becomes visible.
        self.is_stale = true
    end
end

function Service:inc_visibility()
    self.visibility_refcount = self.visibility_refcount + 1
    if self.visibility_refcount == 1 and self.is_stale then
        self:refresh() -- not just run(), so the timer restarts and doesn't fire again shortly after
    end
end

function Service:dec_visibility()
    assert(self.visibility_refcount > 0, "Service:dec_visibility() called more times than inc_visibility()")
    self.visibility_refcount = self.visibility_refcount - 1
end



----------------------------------------------------------------------------------- Ready-made implementations for parse_output, can be passed to derive()
function Service.parse_raw_output(self, stdout)
    return stdout
end

function Service.parse_trimmed_output(self, stdout)
    -- Strip trailing whitespace.
    return (stdout:gsub("%s+$", ""))
end

function Service.parse_json_output(self, stdout)
    -- Convert from a string to a structured json.
    local ok, data = pcall(json.decode, stdout)
    if not ok or type(data) ~= "table" then
        naughty.notify({
            preset  = naughty.config.presets.warn,
            title   = "Invalid JSON from " .. self.friendly_name,
            text    = stdout,
            timeout = 10,
        })
        return nil
    end
    return data
end


-----------------------------------------------------------------------------------
return Service
