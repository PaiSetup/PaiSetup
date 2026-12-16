local gears = require("gears")
local json = require("utils.json")

----------------------------------------------------------------------------------- Basic class definition
-- Preserves state of each screen when it's disconnected and connected again, and when AwesomeWM restarts. Screens are
-- identified by output names (e.g. "DP-0"), so the state follows the physical monitor, no matter in which order the
-- screens are added. Preserved state:
--  - Selected tag of each screen.
--  - Tags of clients of a removed screen. When a screen is removed, AwesomeWM moves all its clients to the first tag
--    of another screen. We remember the original output and tag indices of each client and move it back when the
--    screen is added again. This is cleared whenever the client is re-tagged in any other way, e.g. by the user, so
--    clients moved after the disconnect stay where they were put.
--
-- The state is kept in memory and saved to a file when AwesomeWM restarts. On restart, placements of all clients are
-- saved, not only of those waiting for their screen. AwesomeWM restores clients by itself using _NET_WM_DESKTOP, but
-- it's an index of a tag among tags of all screens, ordered by the time the screens were added, so a screen connected
-- after startup gets someone else's clients. It also holds only one tag per client. Clients are identified in the file
-- by their X window ids, which survive restarts of AwesomeWM, but not of the X session. Hence the file is deleted right
-- after it's loaded, so it can't be applied to unrelated windows later.
--
-- Must be created before any screen is set up, so the state is loaded by the time on_screen_added() is called.
local ScreenState = {}
ScreenState.__index = ScreenState

function ScreenState.new()
    local self = setmetatable({}, ScreenState)
    self.state_path = "/tmp/awesomewm-screen-state" .. os.getenv("DISPLAY") .. ".json" -- saved on restart, separate per display
    self.selected_tags = {} -- index of the selected tag for each output name, updated on screen removal and restart
    self.loaded_client_placements = {} -- client placements loaded from the file keyed by window id, assigned on startup
    self.is_screen_removal_in_progress = false -- set while AwesomeWM moves clients of a removed screen

    -- Load state saved before restart. Clients don't exist yet, so their placements are applied on startup.
    self:_load_from_file()
    self:_connect_file_signals()

    -- AwesomeWM emits request::screen for each tag of a removed screen before deleting the tags, so we can still
    -- read which one was selected.
    tag.connect_signal("request::screen", function(t) self:_save_selected_tag(t.screen) end)

    -- Remember placement of clients of a removed screen and forget it when they're re-tagged in any other way
    client.connect_signal("request::tag", function(c, _, hints) self:_save_client_placement(c, hints) end)
    client.connect_signal("tagged", function(c) self:_clear_client_placement(c) end)
    client.connect_signal("untagged", function(c) self:_clear_client_placement(c) end)
    client.connect_signal("property::screen", function(c) self:_fix_tags_of_moved_client(c) end)

    return self
end



----------------------------------------------------------------------------------- Public methods
function ScreenState:on_screen_added(s)
    -- Must be called after the screen's tags are created.

    -- s.outputs is a table keyed by output name, e.g. { ["DP-0"] = {...} }. next(t) returns its first key without
    -- modifying the table or keeping any iterator state. A screen usually has one output. Mirrored outputs share one
    -- screen, then we get an arbitrary one of them. Screens without outputs keep a name set before, which allows tests
    -- to name fake screens (see screen.fake_add()), otherwise we fall back to the index. The name is stored, because
    -- outputs may be gone by the time the screen is removed.
    s.my_output_name = next(s.outputs) or s.my_output_name or ("screen" .. s.index) -- custom field, not a part of AwesomeWM

    self:_restore_selected_tag(s)
    self:_restore_client_placements(s)
end



----------------------------------------------------------------------------------- Selected tags
function ScreenState:_save_selected_tag(s)
    if s.selected_tag ~= nil then
        self.selected_tags[s.my_output_name] = s.selected_tag.index
    end
end

function ScreenState:_restore_selected_tag(s)
    local index = self.selected_tags[s.my_output_name]
    local t = index and s.tags[index]
    if t ~= nil then
        t:view_only()
    end
end



----------------------------------------------------------------------------------- Client placements
function ScreenState:_save_client_placement(c, hints)
    if hints == nil or hints.reason ~= "screen-removed" then
        return
    end

    -- Tagging signals are emitted synchronously while the screen is being removed. Ignore them until it's done.
    if not self.is_screen_removal_in_progress then
        self.is_screen_removal_in_progress = true
        gears.timer.delayed_call(function() self.is_screen_removal_in_progress = false end)
    end

    -- Keep the original placement. When multiple screens are removed at once, a client may be moved to a screen
    -- which is removed right after.
    if c.my_saved_placement ~= nil then
        return
    end

    c.my_saved_placement = self:_get_current_placement(c) -- custom field, not a part of AwesomeWM
end

function ScreenState:_get_current_placement(c)
    -- Home panel clients are killed together with their screen and sticky clients are on all tags anyway
    if c.is_home_panel or c.sticky then
        return nil
    end

    local tag_indices = {}
    for _, t in ipairs(c:tags()) do
        table.insert(tag_indices, t.index)
    end
    return { output = c.screen.my_output_name, tag_indices = tag_indices }
end

function ScreenState:_clear_client_placement(c)
    if not self.is_screen_removal_in_progress then
        c.my_saved_placement = nil
    end
end

function ScreenState:_fix_tags_of_moved_client(c)
    -- After the removed screen's tags are deleted, AwesomeWM moves its clients to the screen under their position.
    -- AwesomeWM fixes their tags to match the new screen in a delayed call, which runs after the removal is done, so
    -- it would clear the placement. Fix the tags right away the same way, so the delayed call has nothing to do.
    if self.is_screen_removal_in_progress and c.my_saved_placement ~= nil then
        c:to_selected_tags()
    end
end

function ScreenState:_restore_client_placements(s)
    for _, c in ipairs(client.get()) do
        local placement = c.my_saved_placement
        if placement ~= nil and placement.output == s.my_output_name then
            local tags = {}
            for _, index in ipairs(placement.tag_indices) do
                table.insert(tags, s.tags[index])
            end
            if #tags > 0 then
                c:move_to_screen(s)
                c:tags(tags)
            end
            c.my_saved_placement = nil
        end
    end
end



----------------------------------------------------------------------------------- File
function ScreenState:_connect_file_signals()
    awesome.connect_signal("startup", function()
        for _, c in ipairs(client.get()) do
            c.my_saved_placement = self.loaded_client_placements[c.window]
        end
        self.loaded_client_placements = {}

        -- Move clients to their screens. Clients of screens disconnected before or during the restart keep waiting.
        for s in screen do
            self:_restore_client_placements(s)
        end
    end)

    awesome.connect_signal("exit", function(reason_restart)
        if reason_restart then
            self:_save_to_file()
        end
    end)
end

function ScreenState:_save_to_file()
    for s in screen do
        self:_save_selected_tag(s)
    end

    -- Clients waiting for their screen keep their placement, others are saved where they are now
    local client_placements = {}
    for _, c in ipairs(client.get()) do
        local placement = c.my_saved_placement or self:_get_current_placement(c)
        if placement ~= nil then
            table.insert(client_placements, { window = c.window, output = placement.output, tag_indices = placement.tag_indices })
        end
    end

    local file = io.open(self.state_path, "w")
    if file then
        file:write(json.encode({ selected_tags = self.selected_tags, clients = client_placements }))
        file:close()
    end
end

function ScreenState:_load_from_file()
    local file = io.open(self.state_path, "r")
    if not file then
        return
    end
    local content = file:read("a")
    file:close()
    os.remove(self.state_path)

    local ok, data = pcall(json.decode, content)
    if not ok or type(data) ~= "table" then
        return
    end
    self.selected_tags = data.selected_tags or {}
    for _, placement in ipairs(data.clients or {}) do
        self.loaded_client_placements[placement.window] = { output = placement.output, tag_indices = placement.tag_indices }
    end
end



-----------------------------------------------------------------------------------
return ScreenState
