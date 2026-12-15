addon.name    = 'foodhint';
addon.author  = 'chierii-ffxi';
addon.version = '0.1';
addon.desc    = 'Tells you when your food wears off, and once more three minutes later.';

require 'common';
local chat = require 'chat';

local FOOD   = 251;       -- the Food status effect
local AGAIN  = 3 * 60;    -- seconds until the second reminder
local SETTLE = 10;        -- seconds to wait after zoning, while effects reload
local GONE   = 3;         -- checks without food before believing it

local had_food = false;
local missing  = 0;
local again_at = nil;
local next_check, settle_until = 0, 0;

local function alert(text)
    print(chat.header(addon.name) .. chat.colors.Tomato .. text .. chat.colors.Reset);
end

local function has_food()
    for _, buff in pairs(AshitaCore:GetMemoryManager():GetPlayer():GetBuffs()) do
        if (buff == FOOD) then return true; end
    end
    return false;
end

local function forget()
    had_food, missing, again_at = false, 0, nil;
end

ashita.events.register('d3d_present', 'present_cb', function ()
    local now = os.clock();
    if (now < next_check) then return; end
    next_check = now + 1;

    local memory = AshitaCore:GetMemoryManager();
    if (memory:GetPlayer():GetIsZoning() ~= 0 or memory:GetParty():GetMemberServerId(0) == 0) then
        settle_until = now + SETTLE;
        return;
    end
    if (now < settle_until) then return; end

    if (has_food()) then
        had_food, missing, again_at = true, 0, nil;
    elseif (had_food) then
        missing = missing + 1;
        if (missing >= GONE) then
            had_food = false;
            again_at = now + AGAIN;
            alert('Your food has worn off.');
        end
    elseif (again_at ~= nil and now >= again_at) then
        again_at = nil;
        alert('Reminder: still no food.');
    end
end);

ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id == 0x000A) then settle_until = os.clock() + SETTLE; end
    if (e.id == 0x000B) then  -- leaving a zone, or logging out
        if (struct.unpack('B', e.data, 0x04 + 1) == 1) then forget(); end
    end
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/foodhint') then return; end
    e.blocked = true;
    alert('This is what a reminder looks like.');
end);
