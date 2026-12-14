addon.name    = 'fpsguard';
addon.author  = 'chierii-ffxi';
addon.version = '0.14';
addon.desc    = 'Records frame rate, and can limit the characters displayed while it is low.';

require 'common';
local chat = require 'chat';
local settings = require 'settings';
local imgui = require 'imgui';

local FOLDER = AshitaCore:GetInstallPath() .. 'config\\addons\\fpsguard\\';
local LOW    = 45;  -- frames per second counted as a drop in the summary

local frames, worst = 0, 0;
local window_start  = os.clock();
local last_frame    = window_start;
local actions, weaponskills = 0, 0;
local note = '';
local seconds, low_seconds, lowest = 0, 0, nil;

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function log_path()
    return FOLDER .. os.date('%Y-%m-%d') .. '.csv';
end

local function write_line(line)
    ashita.fs.create_directory(FOLDER);
    local path = log_path();
    local new = not ashita.fs.exists(path);
    local f = io.open(path, 'a');
    if (f == nil) then return; end
    if (new) then f:write('time,zone,fps,worst_ms,players,others,actions,weaponskills,note\n'); end
    f:write(line, '\n');
    f:close();
end

-- Characters being drawn within 50 yalms: players, and everything else.
local function count_nearby()
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    local players, others = 0, 0;
    for i = 0, 2302 do
        if (bit.band(entity:GetRenderFlags0(i), 0x200) ~= 0 and entity:GetDistance(i) <= 50 * 50) then
            if (bit.band(entity:GetSpawnFlags(i), 0x0001) ~= 0) then
                players = players + 1;
            else
                others = others + 1;
            end
        end
    end
    return players, others;
end

-- Automatic mode: show fewer characters while the frame rate is low.
local GOOD    = 55;   -- the rate counted as recovered
local BAD_FOR = 5;    -- seconds below LOW before limiting
local WAIT    = 30;   -- seconds at GOOD before restoring
local AWFUL   = 35;   -- second step (armor display, shadows) below this
local saved = settings.load(T{ auto = false, normal = 50, reduced = 25, armor = -1, shadows = -1,  -- -1: unused
    size = 2.0 });             -- marker text size, 1 is the normal font
local sync = 0;       -- steps left to apply the saved value after loading
local limited = false;
local bad, good, wait, restored_at = 0, 0, WAIT, 0;

local function set_models(count)
    AshitaCore:GetChatManager():QueueCommand(1, '/config set 60 ' .. count);
end

local heavy, awful = false, 0;  -- second step in use, seconds below AWFUL

local function set_config(id, value)
    AshitaCore:GetChatManager():QueueCommand(1, ('/config set %d %d'):fmt(id, value));
end

-- PC Armor Display is 0 or 1, so the second step uses the other one.
-- Shadows are 2 (high), 1 (off) or 0 (circles), so the second step uses 1.
local function set_extras(reduce)
    if (saved.armor >= 0) then set_config(165, reduce and (1 - saved.armor) or saved.armor); end
    if (saved.shadows >= 0) then set_config(58, reduce and 1 or saved.shadows); end
    heavy = reduce;
end

local function restore()
    if (heavy) then set_extras(false); end
    awful = 0;
    if (limited) then
        set_models(saved.normal);
        limited, restored_at = false, os.clock();
    end
    bad, good = 0, 0;
end

local function guard(fps)
    if (not saved.auto) then return; end
    -- First seconds in the world: load the config addon, then apply the normal
    -- value, in case the game was closed while the limit was on.
    if (sync > 0) then
        sync = sync - 1;
        if (sync == 1) then
            AshitaCore:GetChatManager():QueueCommand(1, '/addon load config');
        elseif (sync == 0) then
            set_models(saved.normal);
            set_extras(false);
        end
        return;
    end
    if (not limited) then
        bad = (fps < LOW) and bad + 1 or 0;
        if (bad >= BAD_FOR) then
            -- Dropping again soon after restoring: wait longer next time.
            wait = (os.clock() - restored_at < 60) and math.min(wait * 2, 300) or WAIT;
            limited, bad, good = true, 0, 0;
            set_models(saved.reduced);
            message(('%.0f fps, under %d: showing %d characters.'):fmt(fps, LOW, saved.reduced));
        end
    else
        awful = (fps < AWFUL) and awful + 1 or 0;
        if ((saved.armor >= 0 or saved.shadows >= 0) and not heavy and awful >= BAD_FOR) then
            set_extras(true);
            awful, good = 0, 0;
            message(('%.0f fps, under %d: reducing visuals further.'):fmt(fps, AWFUL));
            return;
        end
        good = (fps >= GOOD) and good + 1 or 0;
        -- Undo one step at a time, the second step first.
        if (heavy and good >= wait) then
            set_extras(false);
            good = 0;
            message(('%d fps or better for %d s: visuals are back to normal.'):fmt(GOOD, wait));
        elseif (good >= wait) then
            restore();
            message(('%d fps or better for %d s: showing %d characters.'):fmt(GOOD, wait, saved.normal));
        end
    end
end

local zone_restored = false;  -- tell the player once the zone has loaded

local function sample(now)
    local fps = frames / (now - window_start);
    local memory = AshitaCore:GetMemoryManager();
    if (memory:GetPlayer():GetIsZoning() == 0) then
        local zone = memory:GetParty():GetMemberZone(0);
        local name = AshitaCore:GetResourceManager():GetString('zones.names', zone) or tostring(zone);
        local players, others = count_nearby();
        write_line(('%s,"%s",%.1f,%.0f,%d,%d,%d,%d,"%s"'):fmt(os.date('%H:%M:%S'), name, fps,
            worst * 1000, players, others, actions, weaponskills, (note:gsub('"', "'"))));
        seconds = seconds + 1;
        if (fps < LOW) then low_seconds = low_seconds + 1; end
        lowest = math.min(lowest or fps, fps);
        note = '';
        if (zone_restored) then
            zone_restored = false;
            message(('Zoned: showing %d characters again.'):fmt(saved.normal));
        end
        guard(fps);
    else
        if (limited) then zone_restored = true; end
        restore();
    end
    frames, worst, actions, weaponskills = 0, 0, 0, 0;
    window_start = now;
end

local preview = false;  -- show the marker now, so it can be dragged into place

-- A small tag on screen, only while something is being limited.
local function draw_marker()
    if (not limited and not preview) then return; end
    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0.07, 0.08, 0.11, 0.85 });
    imgui.PushStyleColor(ImGuiCol_Border, { 0.30, 0.36, 0.50, 0.60 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 10);
    imgui.SetNextWindowPos({ 20, 120 }, ImGuiCond_FirstUseEver);
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav);
    if (imgui.Begin('##fpsguard_marker', true, flags)) then
        local text = ('FPS guard: max %d characters'):fmt(saved.reduced);
        if (heavy) then text = text .. ' + visuals'; end
        if (not limited) then text = 'FPS guard: preview (not limiting)'; end
        imgui.PushFont(imgui.GetFont(), imgui.GetFontSize() * saved.size);
        imgui.TextColored({ 1.00, 0.78, 0.35, 1.00 }, text);
        imgui.PopFont();
    end
    imgui.End();
    imgui.PopStyleVar(1);
    imgui.PopStyleColor(2);
end

ashita.events.register('d3d_present', 'present_cb', function ()
    draw_marker();
    local now = os.clock();
    frames = frames + 1;
    worst = math.max(worst, now - last_frame);
    last_frame = now;
    if (now - window_start >= 1) then sample(now); end
end);

-- Action packets: a measure of how much is going off around you.
ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id ~= 0x0028) then return; end
    actions = actions + 1;
    if (ashita.bits.unpack_be(e.data_modified_raw, 82, 4) == 3) then
        weaponskills = weaponskills + 1;
    end
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end

    -- Note settings you change by hand, so their effect shows in the log.
    if (args[1] == '/drawdistance' or (args[1] == '/fps' and tonumber(args[2]) ~= nil)
        or (args[1] == '/config' and args[2] == 'set')) then
        note = e.command;
        return;
    end
    if (args[1] ~= '/fpsguard') then return; end
    e.blocked = true;

    if (args[2] == 'auto') then
        local normal, reduced = tonumber(args[3]), tonumber(args[4]) or 25;
        if (args[3] == 'off') then
            restore();
            saved.auto = false;
            settings.save();
            message('Automatic mode is off.');
        elseif (normal == nil) then
            message('Use /fpsguard auto <your normal value> [low value], or /fpsguard auto off.');
        else
            restore();
            saved.auto, saved.normal, saved.reduced = true, normal, reduced;
            wait, sync = WAIT, 0;
            settings.save();
            message(('Automatic mode is on: %d characters normally, %d under %d fps. Needs the config addon.'):fmt(normal, reduced, LOW));
        end
    elseif (args[2] == 'armor') then
        local value = tonumber(args[3]);
        if (value ~= 0 and value ~= 1 and args[3] ~= 'off') then
            message('Use /fpsguard armor <your normal value, 0 or 1>, or /fpsguard armor off.');
        else
            if (heavy) then set_extras(false); end
            saved.armor = value or -1;
            settings.save();
            message(value and ('Below %d fps, PC Armor Display changes too.'):fmt(AWFUL) or 'The armor step is off.');
        end
    elseif (args[2] == 'shadows') then
        local value = tonumber(args[3]);
        if (value ~= 0 and value ~= 1 and value ~= 2 and args[3] ~= 'off') then
            message('Use /fpsguard shadows <your normal value: 2 high, 1 off, 0 circles>, or /fpsguard shadows off.');
        else
            if (heavy) then set_extras(false); end
            saved.shadows = value or -1;
            settings.save();
            message(value and ('Below %d fps, shadows are turned off too.'):fmt(AWFUL) or 'The shadow step is off.');
        end
    elseif (args[2] == 'marker' and args[3] == 'size') then
        local size = tonumber(args[4]);
        if (size == nil or size < 1 or size > 5) then
            message(('Marker size is %.1f. Use /fpsguard marker size <1 to 5>.'):fmt(saved.size));
        else
            saved.size, preview = size, true;
            settings.save();
            message(('Marker size %.1f. Type /fpsguard marker to hide the preview.'):fmt(size));
        end
    elseif (args[2] == 'marker') then
        preview = not preview;
        message(preview and 'Marker preview on: drag it where you like, then type /fpsguard marker again.'
            or 'Marker preview off. It shows only while limiting.');
    elseif (args[2] == 'mark') then
        note = (#args >= 3) and table.concat(args, ' ', 3) or 'mark';
        message('Marked: ' .. note);
    elseif (seconds == 0) then
        message('No data yet. Recording to ' .. FOLDER);
    else
        message(('Recorded %d s: %d s below %d fps, lowest %.0f. Log: %s'):fmt(
            seconds, low_seconds, LOW, lowest, log_path()));
    end
end);

-- Each character has their own values.
settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then saved = s; end
    limited, heavy, bad, good, awful, sync = false, false, 0, 0, 0, 3;
end);

ashita.events.register('unload', 'unload_cb', restore);

ashita.events.register('load', 'load_cb', function ()
    sync = 3;
    if (saved.auto) then
        message(('Automatic mode is on: %d characters normally, %d under %d fps.'):fmt(saved.normal, saved.reduced, LOW));
    end
    message('Recording frame rate. /fpsguard for a summary, /fpsguard mark <text> to note something.');
end);
