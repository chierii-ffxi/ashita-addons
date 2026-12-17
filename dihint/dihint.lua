addon.name    = 'dihint';
addon.author  = 'chierii-ffxi';
addon.version = '0.6';
addon.desc    = 'Remembers the last Domain Invasion announcement in Unity chat. Read only.';

require 'common';
local chat = require 'chat';

-- One folder for all characters: what one of them hears, the others can ask.
local HOME = AshitaCore:GetInstallPath() .. 'config\\addons\\dihint\\';
local LAST = HOME .. 'last.txt';
local SEEN = HOME .. 'seen.txt';  -- the lines themselves, to check the matching

-- In rotation order. "words" are what gives a place away in a line.
local PLACES = {
    { name = "Escha - Zi'Tah",  words = { "zi'tah", 'zitah', 'qufim' } },
    { name = "Escha - Ru'Aun",  words = { "ru'aun", 'ruaun', 'ru aun' } },
    { name = 'Reisenjima',      words = { 'reisenjima' } },
};
local LEADERS = { 'sylvie', 'apururu' };
local UNITY_MODE = 212;  -- chat mode of Unity leader lines
local WARNING = 10 * 60; -- the announcement comes this long before the fight
local STALE   = 2 * 3600;  -- older than this, the rotation has surely moved on
local ONGOING = 30 * 60; -- without a victory line, call a fight on-going this long

-- What a line says about the fight it names.
local function kind_of(line)
    if (line:find('10 minutes', 1, true)) then return 'soon'; end
    if (line:find('has appeared', 1, true) or line:find('please head to', 1, true)) then return 'on'; end
    if (line:find('beaten', 1, true) or line:find('we won', 1, true) or line:find('is no more', 1, true)) then return 'done'; end
    return 'other';
end

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function has_any(text, words)
    for _, w in ipairs(words) do
        if (text:find(w, 1, true)) then return true; end
    end
    return false;
end

local function place_in(text)
    for i, p in ipairs(PLACES) do
        if (has_any(text, p.words)) then return i; end
    end
    return nil;
end

local function append(path, mode, text)
    ashita.fs.create_directory(HOME);
    local f = io.open(path, mode);
    if (f == nil) then return; end
    f:write(text, '\n');
    f:close();
end

ashita.events.register('text_in', 'text_in_cb', function (e)
    if (e.injected or bit.band(e.mode, 0xFF) ~= UNITY_MODE) then return; end
    local ok, text = pcall(function ()
        return AshitaCore:GetChatManager():ParseAutoTranslate(e.message, true);
    end);
    if (not ok) then text = e.message; end
    text = text:gsub('[\30\31].', ''):gsub('[%c]', ' ');
    local lower = text:lower();
    if (not has_any(lower, LEADERS)) then return; end

    append(SEEN, 'ab', ('%s\t%d\t%s'):fmt(os.date('%Y-%m-%d %H:%M'), bit.band(e.mode, 0xFF), text));
    local place = place_in(lower);
    if (place ~= nil) then
        append(LAST, 'wb', ('%d\t%d\t%s'):fmt(os.time(), place, kind_of(lower)));
    end
end);

local function ago(seconds)
    local minutes = math.floor(seconds / 60);
    if (minutes < 60) then return ('%d min ago'):fmt(minutes); end
    return ('%d h %d min ago'):fmt(math.floor(minutes / 60), minutes % 60);
end

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/dihint') then return; end
    e.blocked = true;

    local when, place, kind;
    local f = io.open(LAST, 'rb');
    if (f ~= nil) then
        when, place, kind = (f:read('*a') or ''):match('^(%d+)\t(%d+)\t?(%a*)');
        f:close();
    end
    local last = PLACES[tonumber(place) or 0];
    if (last == nil) then
        message('No Domain Invasion announcement seen yet.');
        return;
    end
    local age = os.time() - tonumber(when);
    local after = PLACES[tonumber(place) % #PLACES + 1].name;

    if (kind == '') then kind = 'soon'; end  -- files from 0.2

    if (age > STALE) then
        message('No recent information available.');
        message(('Last heard: %s, %s.'):fmt(last.name, ago(age)));
        return;
    end

    if (kind == 'soon' and age < WARNING) then
        message(('NEXT: %s within %d min.'):fmt(last.name, math.ceil((WARNING - age) / 60)));
        message(('Then: %s.'):fmt(after));
        return;
    end

    -- Since the fight started, or since we heard it was on.
    local running = (kind == 'soon') and (age - WARNING) or age;
    if ((kind == 'soon' or kind == 'on') and running < ONGOING) then
        message(('ON-GOING: %s (%s %s).'):fmt(last.name, kind == 'soon' and 'started' or 'heard', ago(running)));
        message(('Then: %s.'):fmt(after));
        return;
    end

    message(('NEXT: %s (time not announced yet).'):fmt(after));
    message(('%s %s %s.'):fmt(last.name, kind == 'done' and 'was beaten' or 'was last heard of', ago(age)));
end);
