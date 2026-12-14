addon.name    = 'chainhint';
addon.author  = 'chierii-ffxi';
addon.version = '0.4';
addon.desc    = 'After your weapon skill, reminds you which of your own can skillchain with it.';

require 'common';
local chat = require 'chat';
local settings = require 'settings';

local weaponskills = require 'weaponskills';

-- Names of the weapon skills you do not want suggested, saved for each character.
local config = settings.load(T{ hidden = T{} });
settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then config = s; end
end);

local function hidden_index(name)
    for i, hidden in ipairs(config.hidden) do
        if (hidden == name) then return i; end
    end
    return nil;
end

-- chains[first][second] = { result, level }
local chains = {
    Transfixion   = { Compression = { 'Compression', 1 }, Scission = { 'Distortion', 2 }, Reverberation = { 'Reverberation', 1 } },
    Compression   = { Transfixion = { 'Transfixion', 1 }, Detonation = { 'Detonation', 1 } },
    Liquefaction  = { Scission = { 'Scission', 1 }, Impaction = { 'Fusion', 2 } },
    Scission      = { Liquefaction = { 'Liquefaction', 1 }, Reverberation = { 'Reverberation', 1 }, Detonation = { 'Detonation', 1 } },
    Reverberation = { Induration = { 'Induration', 1 }, Impaction = { 'Impaction', 1 } },
    Detonation    = { Compression = { 'Gravitation', 2 }, Scission = { 'Scission', 1 } },
    Induration    = { Compression = { 'Compression', 1 }, Reverberation = { 'Fragmentation', 2 }, Impaction = { 'Impaction', 1 } },
    Impaction     = { Liquefaction = { 'Liquefaction', 1 }, Detonation = { 'Detonation', 1 } },
    Gravitation   = { Distortion = { 'Darkness', 3 }, Fragmentation = { 'Fragmentation', 2 } },
    Fragmentation = { Fusion = { 'Light', 3 }, Distortion = { 'Distortion', 2 } },
    Distortion    = { Gravitation = { 'Darkness', 3 }, Fusion = { 'Fusion', 2 } },
    Fusion        = { Fragmentation = { 'Light', 3 }, Gravitation = { 'Gravitation', 2 } },
    Light         = { Light = { 'Light', 4 } },
    Darkness      = { Darkness = { 'Darkness', 4 } },
};

-- Action messages for a skillchain, in this order from 288 (385 when absorbed).
local chain_names = {
    'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction',
};

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

-- The first pair of properties that chains decides the result.
local function combine(first, second)
    for _, a in ipairs(first) do
        for _, b in ipairs(second) do
            local result = chains[a] and chains[a][b];
            if (result ~= nil) then return result; end
        end
    end
    return nil;
end

-- Your currently usable weapon skills that would chain after these properties,
-- strongest first.
local function follow_ups(properties)
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    local found = {};
    for id, ws in pairs(weaponskills) do
        if (player:HasWeaponSkill(id) and hidden_index(ws[1]) == nil) then
            local result = combine(properties, ws[2]);
            if (result ~= nil) then
                table.insert(found, { name = ws[1], result = result[1], level = result[2] });
            end
        end
    end
    table.sort(found, function (a, b)
        if (a.level ~= b.level) then return a.level > b.level; end
        return a.name < b.name;
    end);
    return found;
end

local function remind(title, properties, quiet)
    local parts = {};
    for _, f in ipairs(follow_ups(properties)) do
        table.insert(parts, ('%s (%s)'):fmt(f.name, f.result));
    end
    if (#parts > 0) then
        message(('After %s: %s'):fmt(title, table.concat(parts, ', ')));
    elseif (not quiet) then
        message(('Nothing you can use now chains after %s.'):fmt(title));
    end
end

ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id ~= 0x0028) then return; end
    local raw = e.data_modified_raw;
    if (ashita.bits.unpack_be(raw, 82, 4) ~= 3) then return; end  -- not a weapon skill
    if (ashita.bits.unpack_be(raw, 40, 32) ~= AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0)) then return; end

    local id = ashita.bits.unpack_be(raw, 86, 32);
    local ws = weaponskills[id];
    if (ws == nil or not AshitaCore:GetMemoryManager():GetPlayer():HasWeaponSkill(id)) then return; end
    local result = ashita.bits.unpack_be(raw, 230, 10);
    if (result == 188) then return; end  -- it missed, so nothing was opened

    -- If it closed a skillchain, the next step follows the chain instead.
    if (ashita.bits.unpack_be(raw, 271, 1) == 1) then
        local proc = ashita.bits.unpack_be(raw, 299, 10);
        local name = chain_names[proc - 287] or chain_names[proc - 384];
        if (name ~= nil) then
            remind(name, { name }, true);
            return;
        end
        if (proc >= 767 and proc <= 770) then return; end  -- Radiance, Umbra
    end
    remind(ws[1], ws[2], true);
end);

local function find_weaponskill(typed)
    local wanted = typed:gsub('"', ''):lower();
    for _, ws in pairs(weaponskills) do
        if (ws[1]:lower() == wanted) then return ws; end
    end
    return nil;
end

local function list_hidden()
    if (#config.hidden == 0) then
        message('No weapon skills are hidden.');
    else
        message('Hidden: ' .. table.concat(config.hidden, ', '));
    end
end

local function set_hidden(typed, hide)
    if (not hide and typed:lower() == 'all') then
        config.hidden = T{};
        settings.save();
        message('All weapon skills are suggested again.');
        return;
    end
    local ws = find_weaponskill(typed);
    if (ws == nil) then
        message(('No weapon skill is called "%s". Type the full name.'):fmt(typed));
        return;
    end
    local index = hidden_index(ws[1]);
    if (hide and index == nil) then
        table.insert(config.hidden, ws[1]);
        table.sort(config.hidden);
        settings.save();
    elseif (not hide and index ~= nil) then
        table.remove(config.hidden, index);
        settings.save();
    end
    message(hide and (ws[1] .. ' will not be suggested.') or (ws[1] .. ' can be suggested again.'));
end

-- /chainhint <weapon skill> shows the reminder without using it;
-- hide, show and hidden manage what is left out.
ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/chainhint') then return; end
    e.blocked = true;

    if (args[2] == 'hidden') then
        list_hidden();
        return;
    end
    if ((args[2] == 'hide' or args[2] == 'show') and #args > 2) then
        set_hidden(table.concat(args, ' ', 3):gsub('"', ''), args[2] == 'hide');
        return;
    end

    local ws = find_weaponskill(table.concat(args, ' ', 2));
    if (ws ~= nil) then
        remind(ws[1], ws[2], false);
        return;
    end
    message('/chainhint <weapon skill> to preview, /chainhint hide|show <weapon skill>, /chainhint hidden');
end);
