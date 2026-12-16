addon.name    = 'ahlist';
addon.author  = 'chierii-ffxi';
addon.version = '0.10';
addon.desc    = 'Writes your whole stock to a Markdown file, best auction sellers first. Read only.';

require 'common';
local chat = require 'chat';

local HOME  = AshitaCore:GetInstallPath() .. 'config\\addons\\ahlist\\';
local RULES = HOME .. 'sellers.txt';

-- Containers in the order they are reported. 3 is temporary items.
local CONTAINERS = {
    { 0, 'Inventory' }, { 1, 'Safe' }, { 9, 'Safe 2' }, { 2, 'Storage' }, { 4, 'Locker' },
    { 5, 'Satchel' }, { 6, 'Sack' }, { 7, 'Case' },
    { 8, 'Wardrobe' }, { 10, 'Wardrobe 2' }, { 11, 'Wardrobe 3' }, { 12, 'Wardrobe 4' },
    { 13, 'Wardrobe 5' }, { 14, 'Wardrobe 6' }, { 15, 'Wardrobe 7' }, { 16, 'Wardrobe 8' },
};

local NO_AUCTION, NO_TRADE = 0x0040, 0x4000;
local AH_SLOTS = 7;
local CHAT_LINES = 5;

local DEFAULT_RULES = [[
# What sells on your server. One item name per line; * matches anything.
# Edit and save, then run /ahlist again.

[fast]
Beitetsu
Heavy Metal
Pluton
100 Byne Bill
M. Silverpiece
L. Jadeshell
Lustreless Hide
Lustreless Scale
Lustreless Wing
Old I. Card
Black. I. Card
Rusted I. Card
Heroism Crystal
*Bravery*

# Worth listing even one at a time.
[singles]
Kindred's Medal
Beastmen's Medal
Hero*Aggregate

# 100 of these can be traded in (100-piece or medal). An item may also be in [fast].
[exchange]
Old I. Card
Black. I. Card
Rusted I. Card
1 Byne Bill
T. Whiteshell
O. Bronzepiece

[slow]
*shard*

# Goes back to your main character to craft with.
[main]
Carbite
Fenrite
Ifritite
Shivite
Garudite
Titanite
Ramuite
Leviatite

# Can be stored with an NPC: hand these in to free up space.
[npc]
Beastmen's Seal
Kindred's Seal
*Kin*Crest

# Left out of the file altogether.
[ignore]
*macaron*
Coconut Rusk
*Crepe
Echo Drops
Prism Powder
Silent Oil
Remedy
Antacid
Holy Water
Automat. Oil*
*Daifuku
*Snow Cone
Toolbag*
Shihei
Uchitake
Tsurara
Kawahori-Ogi
Makibishi
Hiraishin
Mizu-Deppo
Jusatsu
Kaginawa
Sairui-Ran
Kodoku
Shinobi-Tabi
Ryuno
Sanjaku-Tenugui
Soshi
Kabenro
Shikanofuda
Chonofuda
Inoshishinofuda
Mokujin
Furusumi
Benigeshi
Fire Crystal
Ice Crystal
Wind Crystal
Earth Crystal
Light*Crystal
Water Crystal
Dark Crystal

# Listed apart, never suggested for the auction house.
[keep]
]];

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function read_rules()
    ashita.fs.create_directory(HOME);
    if (not ashita.fs.exists(RULES)) then
        local f = io.open(RULES, 'w');
        if (f ~= nil) then f:write(DEFAULT_RULES); f:close(); end
    end
    local rules, section = { fast = { }, slow = { }, main = { }, singles = { }, exchange = { }, ignore = { }, keep = { }, npc = { } }, nil;
    local f = io.open(RULES, 'r');
    if (f == nil) then return rules; end
    for line in f:lines() do
        line = line:gsub('^\239\187\191', ''):match('^%s*(.-)%s*$');
        local header = line:match('^%[(%a+)%]$');
        if (header ~= nil) then
            section = rules[header:lower()];
        elseif (section ~= nil and line ~= '' and line:sub(1, 1) ~= '#') then
            local pattern = line:lower():gsub('[%^%$%(%)%%%.%[%]%+%-%?]', '%%%0'):gsub('%*', '.*');
            table.insert(section, '^' .. pattern .. '$');
        end
    end
    f:close();
    return rules;
end

local function matches(patterns, name)
    for _, p in ipairs(patterns) do
        if (name:lower():match(p)) then return true; end
    end
    return false;
end

local function collect()
    local inventory = AshitaCore:GetMemoryManager():GetInventory();
    local resources = AshitaCore:GetResourceManager();
    local items, list = { }, { };
    for _, c in ipairs(CONTAINERS) do
        for index = 1, inventory:GetContainerCountMax(c[1]) do
            local slot = inventory:GetContainerItem(c[1], index);
            if (slot ~= nil and slot.Id > 0 and slot.Id ~= 65535 and slot.Count > 0) then
                local item = items[slot.Id];
                if (item == nil) then
                    local res = resources:GetItemById(slot.Id);
                    if (res ~= nil) then
                        item = {
                            name  = res.Name[1],
                            stack = math.max(res.StackSize, 1),
                            sells = bit.band(res.Flags, NO_AUCTION + NO_TRADE) == 0,
                            total = 0, where = { }, order = { },
                        };
                        items[slot.Id] = item;
                        table.insert(list, item);
                    end
                end
                if (item ~= nil) then
                    item.total = item.total + slot.Count;
                    if (item.where[c[2]] == nil) then
                        item.where[c[2]] = 0;
                        table.insert(item.order, c[2]);
                    end
                    item.where[c[2]] = item.where[c[2]] + slot.Count;
                end
            end
        end
    end
    table.sort(list, function (a, b) return a.name < b.name; end);
    return list;
end

local function places(item)
    local out = { };
    for _, place in ipairs(item.order) do
        table.insert(out, ('%s %d'):fmt(place, item.where[place]));
    end
    return table.concat(out, ', ');
end

-- Full stacks and what is left over. Things that do not stack count one each.
local function stacks(item)
    if (item.stack == 1) then return tostring(item.total); end
    local full, rest = math.floor(item.total / item.stack), item.total % item.stack;
    return ('%d x %d + %d'):fmt(full, item.stack, rest);
end

local function table_of(out, title, list)
    if (#list == 0) then return; end
    table.insert(out, '## ' .. title);
    table.insert(out, '');
    table.insert(out, '| Item | Total | Stacks | Where |');
    table.insert(out, '|---|---:|---|---|');
    for _, i in ipairs(list) do
        table.insert(out, ('| %s | %d | %s | %s |'):fmt(i.name, i.total, stacks(i), places(i)));
    end
    table.insert(out, '');
end

local function is_wardrobe(place)
    return place:match('^Wardrobe') ~= nil;
end

-- How many of an item are outside the wardrobes.
local function loose(item)
    local n = 0;
    for _, place in ipairs(item.order) do
        if (not is_wardrobe(place)) then n = n + item.where[place]; end
    end
    return n;
end

-- One table per container, so an item kept in two places shows in both.
-- The wardrobes go together at the end.
local function by_place(out, title, list)
    if (#list == 0) then return; end
    table.insert(out, '## ' .. title);
    table.insert(out, '');
    for _, c in ipairs(CONTAINERS) do
        local place, rows = c[2], { };
        if (not is_wardrobe(place)) then
            for _, i in ipairs(list) do
                if (i.where[place] ~= nil) then
                    local also = { };
                    for _, p in ipairs(i.order) do
                        if (p ~= place) then table.insert(also, ('%s %d'):fmt(p, i.where[p])); end
                    end
                    local count = i.where[place];
                    table.insert(rows, ('| %s | %d | %s | %s |'):fmt(i.name, count,
                        stacks({ total = count, stack = i.stack }), table.concat(also, ', ')));
                end
            end
        end
        if (#rows > 0) then
            table.insert(out, '### ' .. place);
            table.insert(out, '');
            table.insert(out, '| Item | Here | Stacks | Also in |');
            table.insert(out, '|---|---:|---|---|');
            for _, row in ipairs(rows) do table.insert(out, row); end
            table.insert(out, '');
        end
    end

    local rows = { };
    for _, i in ipairs(list) do
        local places_in, n = { }, 0;
        for _, p in ipairs(i.order) do
            if (is_wardrobe(p)) then
                table.insert(places_in, ('%s %d'):fmt(p, i.where[p]));
                n = n + i.where[p];
            end
        end
        if (n > 0) then
            table.insert(rows, ('| %s | %d | %s |'):fmt(i.name, n, table.concat(places_in, ', ')));
        end
    end
    if (#rows > 0) then
        table.insert(out, '### Wardrobes - gear, NOT FOR SALE');
        table.insert(out, '');
        table.insert(out, '| Item | Total | Where |');
        table.insert(out, '|---|---:|---|');
        for _, row in ipairs(rows) do table.insert(out, row); end
        table.insert(out, '');
    end
end

local function export()
    local name = AshitaCore:GetMemoryManager():GetParty():GetMemberName(0);
    if (name == nil or name == '') then message('Log in first.'); return; end

    local rules = read_rules();
    local ready, short, other, slow, keep, bound = { }, { }, { }, { }, { }, 0;
    local main, singles, exchange, npc = { }, { }, { }, { };
    for _, item in ipairs(collect()) do
        if (matches(rules.ignore, item.name)) then
            -- left out on purpose
        elseif (matches(rules.npc, item.name)) then
            table.insert(npc, item);
        elseif (matches(rules.main, item.name)) then
            table.insert(main, item);
        elseif (matches(rules.exchange, item.name) and not matches(rules.fast, item.name)) then
            table.insert(exchange, item);
        elseif (not item.sells) then
            bound = bound + 1;
        elseif (matches(rules.keep, item.name)) then
            table.insert(keep, item);
        elseif (matches(rules.singles, item.name)) then
            table.insert(singles, item);
        elseif (matches(rules.fast, item.name)) then
            table.insert(item.total >= item.stack and ready or short, item);
        elseif (matches(rules.slow, item.name)) then
            table.insert(slow, item);
        else
            table.insert(other, item);
        end
    end

    -- Things that can be traded in AND sell well show in both tables.
    for _, item in ipairs(collect()) do
        if (matches(rules.exchange, item.name) and matches(rules.fast, item.name)) then
            table.insert(exchange, item);
        end
    end

    local out = { '# Stock of ' .. name, '', os.date('%Y-%m-%d %H:%M'), '' };

    -- The next listings: fast sellers first, then other full stacks.
    local next_up = { };
    local function fill(list, label)
        for _, i in ipairs(list) do
            for _ = 1, math.floor(i.total / i.stack) do
                if (#next_up >= AH_SLOTS) then return; end
                local amount = (i.stack > 1) and (' x' .. i.stack) or '';
                table.insert(next_up, ('%d. %s%s (%s) - %s'):fmt(#next_up + 1, i.name, amount, label, places(i)));
            end
        end
    end
    fill(ready, 'fast');
    for _, i in ipairs(singles) do
        if (#next_up >= AH_SLOTS) then break; end
        table.insert(next_up, ('%d. %s, single (%d in stock) - %s'):fmt(#next_up + 1, i.name, i.total, places(i)));
    end
    local full_stacks = { };
    for _, i in ipairs(other) do
        if (i.stack > 1 and loose(i) >= i.stack) then
            table.insert(full_stacks, { name = i.name, stack = i.stack, total = loose(i), where = i.where, order = i.order });
        end
    end
    fill(full_stacks, 'not rated');
    if (#next_up > 0) then
        table.insert(out, '## List next');
        table.insert(out, '');
        for _, line in ipairs(next_up) do table.insert(out, line); end
        table.insert(out, '');
    end

    table_of(out, 'Store with an NPC', npc);
    table_of(out, 'Send to your main to craft', main);
    if (#exchange > 0) then
        table.insert(out, '## Can be traded in by the 100');
        table.insert(out, '');
        table.insert(out, '| Item | Total | Trades now | Left over | Where |');
        table.insert(out, '|---|---:|---:|---:|---|');
        for _, i in ipairs(exchange) do
            table.insert(out, ('| %s | %d | %d | %d | %s |'):fmt(i.name, i.total, math.floor(i.total / 100), i.total % 100, places(i)));
        end
        table.insert(out, '');
    end
    table_of(out, 'Worth selling one at a time', singles);
    table_of(out, 'Fast sellers, ready', ready);
    table_of(out, 'Fast sellers, not yet a full stack', short);
    by_place(out, 'Not rated', other);
    table_of(out, 'Slow sellers', slow);
    table_of(out, 'Keep', keep);
    table.insert(out, ('%d other items cannot be auctioned and are left out.'):fmt(bound));

    local path = HOME .. name .. '.md';
    local f = io.open(path, 'w');
    if (f == nil) then message('Could not write ' .. path); return; end
    f:write(table.concat(out, '\n'), '\n');
    f:close();
    message('Written: ' .. path);

    if (#next_up == 0) then
        message('Nothing ready to list.');
        return;
    end
    message('List next:');
    for i = 1, math.min(#next_up, CHAT_LINES) do
        message(next_up[i]);
    end
end

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/ahlist') then return; end
    e.blocked = true;
    export();
end);
