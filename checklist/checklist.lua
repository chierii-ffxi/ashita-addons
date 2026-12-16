addon.name    = 'checklist';
addon.author  = 'chierii-ffxi';
addon.version = '0.5';
addon.desc    = 'Daily, weekly and monthly to-do window. Display only.';

require 'common';
local imgui    = require 'imgui';
local settings = require 'settings';

-------------------------------------------------------------------------------
-- STARTING TASKS. In game, "Edit tasks" adds, renames or removes them per character.
-- The first value is a unique id (it stores your tick), the second is the text,
-- the optional third is a goal for tasks you finish in steps (e.g. 3 of 15).
-------------------------------------------------------------------------------
local sections = {
    { key = 'daily', title = 'Daily', color = { 0.35, 0.80, 0.95, 1.0 }, tasks = {
        { 'domain',   'Domain Invasion' },
        { 'gobbie',   'Gob box' },
        { 'einherj',  'Einherjar (1 only)' },
        { 'alex',     'Trade currency (relic, mythic, ...)' },
        { 'shards',   'Farm / trade shards for weapon upgrades' },
        { 'plate',    'Limbus gear: buy materials / upgrade' },
        { 'vanabout', "Vana'bout (if up)" },
    } },
    { key = 'weekly', title = 'Weekly', color = { 0.70, 0.60, 0.98, 1.0 }, tasks = {
        { 'ambuseal', 'Ambuscade for seal' },
        { 'sparks',   'Convert Sparks / Unity points' },
        { 'temcode',  'Free Temenos code (maybe 2 per week)', 2 },
        { 'temchest', 'Temenos chest' },
        { 'apocode',  'Free Apollyon code (maybe 2 per week)', 2 },
        { 'apochest', 'Apollyon chest (one per week)' },
    } },
    { key = 'monthly', title = 'Monthly (version update)', color = { 0.98, 0.75, 0.35, 1.0 }, tasks = {
        { 'logincmp', 'Check login campaign' },
        { 'eventcmp', 'Check event campaign status' },
        { 'exchange', 'Before update: Ambu / Login points exchanged?' },
        { 'peculiar', '[ROE] Peculiar Footprints', 15 },
        { 'trove',    '[ROE] Content > Aman Trove' },
        { 'deeds',    '[ROE] Monthly Objectives', 4 },
    } },
};

local default_settings = T{
    visible = true,
    cycle   = 1,     -- advances when you press "Version updated"
    done    = T{ },  -- task id -> period in which it was ticked
    added   = T{ daily = T{ }, weekly = T{ }, monthly = T{ } },  -- your own tasks
    removed = T{ },  -- ids of starting tasks you removed
    next_id = 1,
    goal    = T{ },  -- task id -> goal you set in "Edit tasks"
    count   = T{ },  -- task id -> { period, steps done }
    names   = T{ },  -- task id -> your wording
    notes   = T{ '', '', '' },  -- the three lines under "Notes"
};

local config  = settings.load(default_settings);
local confirm = false;
local editing = false;
local buffers = { };     -- text boxes for renaming, filled while editing
local notes   = { };     -- text boxes of the notes
local inputs  = { daily = { '' }, weekly = { '' }, monthly = { '' } };

settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then config, notes = s, { }; end
    settings.save();
end);

-------------------------------------------------------------------------------
-- Resets. JST is UTC+9. Weekly rolls over Sunday 24:00 JST (Monday 00:00).
-------------------------------------------------------------------------------
local DAY = 86400;

local function jst() return os.time() + 9 * 3600; end

local function period(key)
    if (key == 'daily') then return math.floor(jst() / DAY); end
    -- Day 4 after 1970-01-01 was a Monday.
    if (key == 'weekly') then return math.floor((math.floor(jst() / DAY) - 4) / 7); end
    return config.cycle;
end

local function time_left(key)
    local now = jst();
    if (key == 'daily') then return DAY - (now % DAY); end
    return 7 * DAY - ((now - 4 * DAY) % (7 * DAY));
end

local function pretty(s)
    local d, h, m = math.floor(s / DAY), math.floor(s % DAY / 3600), math.floor(s % 3600 / 60);
    if (d > 0) then return ('%dd %dh'):fmt(d, h); end
    return ('%dh %02dm'):fmt(h, m);
end

-------------------------------------------------------------------------------
-- Drawing
-------------------------------------------------------------------------------
local WIDTH = 380;

local function task_list(sec)
    local list = { };
    for _, t in ipairs(sec.tasks) do
        if (not config.removed[t[1]]) then table.insert(list, t); end
    end
    for _, t in ipairs(config.added[sec.key]) do table.insert(list, t); end
    return list;
end

local function add_task(key)
    local text = inputs[key][1]:match('^%s*(.-)%s*$');
    if (text == '') then return; end
    table.insert(config.added[key], { 'u' .. config.next_id, text });
    config.next_id = config.next_id + 1;
    inputs[key][1] = '';
    settings.save();
end

local function remove_task(key, id)
    local own = config.added[key];
    for i, t in ipairs(own) do
        if (t[1] == id) then
            table.remove(own, i);
            config.done[id] = nil;
            settings.save();
            return;
        end
    end
    config.removed[id] = true;  -- a starting task: hide it, so it can be restored
    settings.save();
end

local function name_of(t)
    return config.names[t[1]] or t[2];
end

local function goal_of(t)
    return config.goal[t[1]] or t[3] or 1;
end

local function steps(t, now)
    local goal = goal_of(t);
    if (config.done[t[1]] == now) then return goal, goal; end
    local c = config.count[t[1]];
    if (c ~= nil and c[1] == now) then return math.min(c[2], goal), goal; end
    return 0, goal;
end

local function set_steps(t, n, now)
    local id, goal = t[1], goal_of(t);
    n = math.max(0, math.min(n, goal));
    config.done[id] = (n == goal) and now or nil;
    config.count[id] = (n > 0 and n < goal) and T{ now, n } or nil;
    settings.save();
end

local function draw_task(sec, t, now)
    local id = t[1];
    if (editing) then
        if (imgui.Button('x##del_' .. id)) then remove_task(sec.key, id); end
        imgui.SameLine();
        local value = { goal_of(t) };
        imgui.PushItemWidth(80);
        if (imgui.InputInt('##goal_' .. id, value)) then
            config.goal[id] = math.max(1, math.min(value[1], 999));
            settings.save();
        end
        imgui.PopItemWidth();
        imgui.SameLine();

        buffers[id] = buffers[id] or { name_of(t) };
        imgui.PushItemWidth(WIDTH - 110);
        if (imgui.InputText('##name_' .. id, buffers[id], 128)) then
            local text = buffers[id][1]:match('^%s*(.-)%s*$');
            if (text ~= '') then  -- an emptied box keeps the old wording
                config.names[id] = text;
                settings.save();
            end
        end
        imgui.PopItemWidth();
        return;
    end

    local n, goal = steps(t, now);
    local ticked = n == goal;
    local box = { ticked };
    if (ticked) then imgui.PushStyleColor(ImGuiCol_Text, { 0.50, 0.52, 0.58, 1.0 }); end
    if (imgui.Checkbox(name_of(t) .. '##' .. id, box)) then set_steps(t, box[1] and goal or 0, now); end
    if (ticked) then imgui.PopStyleColor(); end

    if (goal > 1) then
        imgui.Indent(28);
        if (imgui.Button('-##less_' .. id, { 24, 0 })) then set_steps(t, n - 1, now); end
        imgui.SameLine();
        imgui.PushStyleColor(ImGuiCol_PlotHistogram, sec.color);
        imgui.PushStyleColor(ImGuiCol_Text, { 1.0, 1.0, 1.0, 1.0 });
        imgui.ProgressBar(n / goal, { WIDTH - 100, 19 }, ('%d / %d'):fmt(n, goal));
        imgui.PopStyleColor(2);
        imgui.SameLine();
        if (imgui.Button('+##more_' .. id, { 24, 0 })) then set_steps(t, n + 1, now); end
        imgui.Unindent(28);
    end
end

local function draw_section(sec)
    local list = task_list(sec);
    local now, count, total = period(sec.key), 0, 0;
    for _, t in ipairs(list) do
        local n, goal = steps(t, now);
        if (n == goal) then count = count + 1; end
        total = total + n / goal;
    end

    imgui.PushStyleColor(ImGuiCol_Text, sec.color);
    local open = imgui.CollapsingHeader(('%s   %d/%d###%s'):fmt(sec.title, count, #list, sec.key), ImGuiTreeNodeFlags_DefaultOpen);
    imgui.PopStyleColor();
    if (not open) then return; end

    imgui.PushStyleColor(ImGuiCol_PlotHistogram, sec.color);
    imgui.ProgressBar(total / math.max(#list, 1), { WIDTH, 5 }, '');
    imgui.PopStyleColor();

    if (sec.key ~= 'monthly') then
        imgui.TextDisabled('resets in ' .. pretty(time_left(sec.key)));
    end

    for _, t in ipairs(list) do draw_task(sec, t, now); end

    if (editing) then
        imgui.PushItemWidth(WIDTH - 60);
        local entered = imgui.InputText('##new_' .. sec.key, inputs[sec.key], 128, ImGuiInputTextFlags_EnterReturnsTrue);
        imgui.PopItemWidth();
        imgui.SameLine();
        if (imgui.Button('Add##' .. sec.key) or entered) then add_task(sec.key); end
    end

    if (sec.key == 'monthly') then
        imgui.Spacing();
        if (not confirm) then
            if (imgui.Button('Version updated: reset monthly')) then confirm = true; end
        else
            if (imgui.Button('Yes, reset')) then
                config.cycle = config.cycle + 1;
                confirm = false;
                settings.save();
            end
            imgui.SameLine();
            if (imgui.Button('Cancel')) then confirm = false; end
        end
    end
    imgui.Spacing();
end

local function draw_notes()
    if (not imgui.CollapsingHeader('Notes###notes', ImGuiTreeNodeFlags_DefaultOpen)) then return; end
    imgui.PushItemWidth(WIDTH);
    for i = 1, 3 do
        notes[i] = notes[i] or { config.notes[i] or '' };
        if (imgui.InputText('##note_' .. i, notes[i], 128)) then
            config.notes[i] = notes[i][1];
            settings.save();
        end
    end
    imgui.PopItemWidth();
    imgui.Spacing();
end

ashita.events.register('d3d_present', 'present_cb', function ()
    if (not config.visible) then return; end

    local colors = {
        { ImGuiCol_WindowBg,       { 0.07, 0.08, 0.11, 0.94 } },
        { ImGuiCol_TitleBg,        { 0.10, 0.12, 0.17, 1.00 } },
        { ImGuiCol_TitleBgActive,  { 0.14, 0.17, 0.25, 1.00 } },
        { ImGuiCol_Border,         { 0.30, 0.36, 0.50, 0.60 } },
        { ImGuiCol_Header,         { 0.14, 0.17, 0.24, 1.00 } },
        { ImGuiCol_HeaderHovered,  { 0.20, 0.25, 0.35, 1.00 } },
        { ImGuiCol_HeaderActive,   { 0.24, 0.30, 0.42, 1.00 } },
        { ImGuiCol_FrameBg,        { 0.15, 0.17, 0.23, 1.00 } },
        { ImGuiCol_FrameBgHovered, { 0.22, 0.26, 0.36, 1.00 } },
        { ImGuiCol_CheckMark,      { 0.45, 0.90, 0.60, 1.00 } },
        { ImGuiCol_Button,         { 0.18, 0.22, 0.32, 1.00 } },
        { ImGuiCol_ButtonHovered,  { 0.28, 0.34, 0.48, 1.00 } },
    };
    for _, c in ipairs(colors) do imgui.PushStyleColor(c[1], c[2]); end
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 10);
    imgui.PushStyleVar(ImGuiStyleVar_FrameRounding, 5);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 14, 12 });
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, { 8, 6 });

    local is_open = { true };
    if (imgui.Begin('Checklist', is_open, ImGuiWindowFlags_AlwaysAutoResize)) then
        for _, sec in ipairs(sections) do draw_section(sec); end
        draw_notes();
        imgui.Separator();
        if (editing) then
            imgui.TextDisabled('Number = steps needed to finish. Click a name to change it.');
        end
        if (imgui.Button(editing and 'Done editing' or 'Edit tasks')) then
            editing = not editing;
            buffers = { };
        end
        if (editing and next(config.removed) ~= nil) then
            imgui.SameLine();
            if (imgui.Button('Restore removed')) then
                config.removed = T{ };
                settings.save();
            end
        end
    end
    imgui.End();

    imgui.PopStyleVar(4);
    imgui.PopStyleColor(#colors);

    if (not is_open[1]) then
        config.visible = false;
        settings.save();
    end
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/checklist') then return; end
    e.blocked = true;
    config.visible = not config.visible;
    settings.save();
end);
