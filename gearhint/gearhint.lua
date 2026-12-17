addon.name    = 'gearhint';
addon.author  = 'chierii-ffxi';
addon.version = '0.4';
addon.desc    = 'When you change job, lists gear from your macros that is out of reach. Read only.';

-- Equipment set and macro file layouts as documented by Hamham-Fenrir
-- (print_equipset / print_macrobook), the same ones bookexport reads.

require 'common';
local chat     = require 'chat';
local settings = require 'settings';
local ffi      = require 'ffi';

pcall(ffi.cdef, [[
    int MultiByteToWideChar(unsigned int cp, unsigned long flags, const char* src, int srclen, wchar_t* dst, int dstlen);
    int WideCharToMultiByte(unsigned int cp, unsigned long flags, const wchar_t* src, int srclen, char* dst, int dstlen, const char* def, int* used);
]]);

local function to_utf8(s)
    if (s == '') then return s; end
    local wlen = ffi.C.MultiByteToWideChar(932, 0, s, #s, nil, 0);
    local wide = ffi.new('wchar_t[?]', wlen);
    ffi.C.MultiByteToWideChar(932, 0, s, #s, wide, wlen);
    local len = ffi.C.WideCharToMultiByte(65001, 0, wide, wlen, nil, 0, nil, nil);
    local out = ffi.new('char[?]', len);
    ffi.C.WideCharToMultiByte(65001, 0, wide, wlen, out, len, nil, nil);
    return ffi.string(out, len);
end

local default_settings = T{
    root   = 'C:\\Program Files (x86)\\PlayOnline\\SquareEnix\\FINAL FANTASY XI\\USER\\',
    folder = '',  -- your character's folder inside USER
};
local config = settings.load(default_settings);

settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then config = s; end
    settings.save();
end);

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function read_file(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local data = f:read('*a');
    f:close();
    return data;
end

local function item_name(id)
    local item = AshitaCore:GetResourceManager():GetItemById(id);
    if (item == nil or item.Name[1] == nil) then return ('item %d'):fmt(id); end
    return item.Name[1];
end

local function folder_path()
    local root = config.root:gsub('\\*$', '') .. '\\';
    return root .. config.folder .. '\\';
end

-------------------------------------------------------------------------------
-- Which equipsets do the macros of this job call?
-------------------------------------------------------------------------------
local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM',
               'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };

-- Text up to the first zero byte. Anything after it is leftover from an older
-- entry. Auto-translate codes (FD .. .. .. .. FD) may contain zeros themselves,
-- and macros often start with one for the command, so they must be decoded.
local function decode(raw)
    local parts, i = { }, 1;
    while (i <= #raw) do
        local b = raw:byte(i);
        if (b == 0xFD and raw:byte(i + 5) == 0xFD) then
            local kind, hi, lo = raw:byte(i + 1), raw:byte(i + 3), raw:byte(i + 4);
            local text;
            if (kind == 0x07) then
                text = '{' .. item_name(hi * 256 + lo) .. '}';
            elseif (kind == 0x0A) then
                text = '{' .. item_name(hi * 256) .. '}';
            else
                local ok, result = pcall(function ()
                    return AshitaCore:GetChatManager():ParseAutoTranslate(raw:sub(i, i + 5), true);
                end);
                text = ok and result or '{?}';
                text = text:gsub('\239\039', '{'):gsub('\239%(', '}');
            end
            table.insert(parts, text);
            i = i + 6;
        elseif (b == 0) then
            break;
        else
            table.insert(parts, string.char(b));
            i = i + 1;
        end
    end
    return table.concat(parts);
end

local function text_of(raw) return decode(raw); end

local function count(t)
    local n = 0;
    for _ in pairs(t) do n = n + 1; end
    return n;
end

-- Books whose name starts with the job, such as "BLM" or "PLDvanilla".
local function job_books(dir, job)
    local books, all = { }, { };
    for n, file in ipairs({ 'mcr.ttl', 'mcr_2.ttl' }) do
        local data = read_file(dir .. file);
        for i = 0, 19 do
            local start = 25 + i * 16;
            if (data ~= nil and #data >= start + 15) then
                local name = text_of(data:sub(start, start + 15));
                if (name ~= '') then table.insert(all, name); end
                if (name:sub(1, #job):upper() == job) then books[(n - 1) * 20 + i + 1] = name; end
            end
        end
    end
    return books, all;
end

-- The item named by a /equip line: /equip body "Some Item", or an auto-translated name.
local function equip_item(line)
    local rest = line:match('^{?/equip}?%s+%S+%s+(.-)%s*$');
    if (rest == nil) then return nil; end
    local name = rest:match('^"([^"]+)"') or rest:match('^{([^}]+)}') or rest:match('^([^%s<]+)');
    if (name == nil) then return nil; end
    return (name:gsub('[{}]', ''));  -- auto-translated names inside quotes keep their braces
end

-- The equipset numbers that macros in these books call, and the item names
-- that /equip lines name.
local function called_sets(dir, books)
    local sets, names = { }, { };
    for num = 0, 399 do
        if (books[math.floor(num / 10) + 1] ~= nil) then
            local data = read_file(('%smcr%s.dat'):fmt(dir, num == 0 and '' or tostring(num)));
            if (data ~= nil) then
                for m = 0, 19 do
                    local start = 29 + m * 380;
                    if (#data >= start + 373) then
                        for n = 0, 5 do
                            local line = text_of(data:sub(start + n * 61, start + n * 61 + 60));
                            local set = tonumber(line:match('^{?/equipset}?%s+(%d+)'));
                            if (set ~= nil) then sets[set] = true; end
                            local name = equip_item(line);
                            if (name ~= nil) then names[name] = true; end
                        end
                    end
                end
            end
        end
    end
    return sets, names;
end

-- How many of each item the given equipsets need at once (the largest need of any one set).
local function needed_items(dir, sets)
    local need = { };
    local files = { };
    for number in pairs(sets) do
        local file, set = math.floor((number - 1) / 20), (number - 1) % 20;
        files[file] = files[file] or read_file(('%ses%d.dat'):fmt(dir, file)) or false;
        local data = files[file];
        local start = 25 + set * 80;
        if (data and #data >= start + 79) then
            local here = { };
            for slot = 1, 16 do
                local p = start + 16 + (slot - 1) * 4;
                local storage, _, lo, hi = data:byte(p, p + 3);
                local id = lo + hi * 256;
                if (storage ~= 0 and id ~= 0) then here[id] = (here[id] or 0) + 1; end
            end
            for id, count in pairs(here) do need[id] = math.max(need[id] or 0, count); end
        end
    end
    return need;
end

-------------------------------------------------------------------------------
-- What do you have within reach?
-------------------------------------------------------------------------------
local PLACES = {
    [0] = 'Inventory', [1] = 'Safe', [2] = 'Storage', [4] = 'Locker', [5] = 'Satchel', [6] = 'Sack',
    [7] = 'Case', [8] = 'Wardrobe', [9] = 'Safe 2', [10] = 'Wardrobe 2', [11] = 'Wardrobe 3',
    [12] = 'Wardrobe 4', [13] = 'Wardrobe 5', [14] = 'Wardrobe 6', [15] = 'Wardrobe 7', [16] = 'Wardrobe 8',
};
local REACHABLE = { [0] = true, [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };

-- have[name] = { [container] = count } for every container the game has loaded.
-- Items are matched by name: weapons and armor come in many versions (levels,
-- item levels, upgraded or augmented) that share a name but not an item id.
local function scan_bags()
    local inventory = AshitaCore:GetMemoryManager():GetInventory();
    local have = { };
    for container = 0, 16 do
        local size = inventory:GetContainerCountMax(container);
        for index = 1, size do
            local item = inventory:GetContainerItem(container, index);
            if (item ~= nil and item.Id ~= 0 and item.Id ~= 65535) then
                local key = item_name(item.Id):lower();
                have[key] = have[key] or { };
                have[key][container] = (have[key][container] or 0) + math.max(item.Count, 1);
            end
        end
    end
    return have;
end

local function reachable_count(where)
    local total = 0;
    for container, count in pairs(where or { }) do
        if (REACHABLE[container]) then total = total + count; end
    end
    return total;
end

-------------------------------------------------------------------------------
-- The check
-------------------------------------------------------------------------------
local function check(job, always)
    if (config.folder == '') then
        if (always) then message('Tell me your character folder first: /gearhint folder <name>  (the same one bookexport uses)'); end
        return;
    end
    local dir = folder_path();
    local books, all = job_books(dir, job);
    if (next(books) == nil) then
        if (always) then
            message(('No macro book name starts with %s, so there is nothing to check.'):fmt(job));
            message(('Looked in %s and found %d book names%s'):fmt(dir, #all, #all > 0 and (': ' .. table.concat(all, ', ', 1, math.min(#all, 12))) or '.'));
        end
        return;
    end
    local sets, names = called_sets(dir, books);
    local need, label = { }, { };   -- by lower-case name
    for id, n in pairs(needed_items(dir, sets)) do
        local name = item_name(id);
        local key = name:lower();
        need[key], label[key] = math.max(need[key] or 0, n), name;
    end
    for name in pairs(names) do
        local key = name:lower();
        need[key], label[key] = math.max(need[key] or 0, 1), label[key] or name;
    end
    if (next(need) == nil) then
        if (always) then message(('Your %s macros call no equipsets or /equip lines.'):fmt(job)); end
        return;
    end

    local have = scan_bags();
    local out, total = { }, 0;   -- out[place] = { names }
    for key, wanted in pairs(need) do
        if (reachable_count(have[key]) < wanted) then
            total = total + 1;
            local place = 'not found';
            for container, _ in pairs(have[key] or { }) do place = PLACES[container] or ('bag ' .. container); end
            out[place] = out[place] or { };
            table.insert(out[place], label[key]);
        end
    end

    if (total == 0) then
        if (always) then message(('%s: all %d pieces from your macros are within reach.'):fmt(job, count(need))); end
        return;
    end
    message(('%s: %d of %d pieces from your macros are out of reach.'):fmt(job, total, count(need)));
    local places = { };
    for place in pairs(out) do table.insert(places, place); end
    table.sort(places);
    for _, place in ipairs(places) do
        local names = out[place];
        table.sort(names);
        local shown = { };
        for i = 1, math.min(#names, 10) do shown[i] = names[i]; end
        local more = (#names > 10) and (' (+%d more)'):fmt(#names - 10) or '';
        print(chat.header(addon.name):append(chat.warning(('  %s: %s%s'):fmt(place, table.concat(shown, ', '), more))));
    end
end

-------------------------------------------------------------------------------
-- Watching for a job change
-------------------------------------------------------------------------------
local last_job, next_look, settle_until, pending = 0, 0, 0, nil;
local debug_on = false;

ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id == 0x000A) then settle_until = os.clock() + 10; last_job = 0; end  -- zoning or logging in
    if (e.id == 0x001B or e.id == 0x0061) then next_look = 0; end                -- job or stats changed: look soon
end);

ashita.events.register('d3d_present', 'present_cb', function ()
    local now = os.clock();
    if (now < next_look) then return; end
    next_look = now + 1;
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    if (player:GetIsZoning() ~= 0 or now < settle_until) then return; end

    local job = player:GetMainJob();
    if (job == 0) then job = AshitaCore:GetMemoryManager():GetParty():GetMemberMainJob(0); end
    if (job == 0 or JOBS[job] == nil) then return; end
    if (last_job == 0) then last_job = job; return; end   -- first look after logging in or zoning: just note it
    if (job ~= last_job) then
        if (debug_on) then message(('Job changed: %s to %s. Checking in 3 seconds.'):fmt(JOBS[last_job] or '?', JOBS[job])); end
        last_job = job;
        pending = now + 3;  -- give the game a moment to update your bags
    end
    if (pending ~= nil and now >= pending) then
        pending = nil;
        check(JOBS[job], false);
    end
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/gearhint') then return; end
    e.blocked = true;

    if (args[2] == 'folder') then
        if (#args >= 3) then
            config.folder = table.concat(args, ' ', 3):gsub('"', '');
            settings.save();
        end
        message('Character folder: ' .. (config.folder ~= '' and config.folder or '(not set)'));
    elseif (args[2] == 'debug') then
        debug_on = not debug_on;
        local player = AshitaCore:GetMemoryManager():GetPlayer();
        message(('Debug %s. Main job now: %s (player %d, party %d).'):fmt(debug_on and 'on' or 'off',
            JOBS[player:GetMainJob()] or '?', player:GetMainJob(), AshitaCore:GetMemoryManager():GetParty():GetMemberMainJob(0)));
    elseif (args[2] == 'bags') then
        local inventory = AshitaCore:GetMemoryManager():GetInventory();
        for container = 0, 16 do
            message(('%s: %d of %d'):fmt(PLACES[container] or ('Bag ' .. container),
                inventory:GetContainerCount(container), inventory:GetContainerCountMax(container)));
        end
    else
        local job = JOBS[AshitaCore:GetMemoryManager():GetPlayer():GetMainJob()];
        if (job == nil) then
            message('Log in first.');
        else
            check(args[2] and args[2]:upper() or job, true);
        end
    end
end);
