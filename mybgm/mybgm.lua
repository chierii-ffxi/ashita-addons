addon.name    = 'mybgm';
addon.author  = 'chierii-ffxi';
addon.version = '0.3';
addon.desc    = 'Shuffles your own music with mpv in place of the game music.';

require 'common';
local chat     = require 'chat';
local settings = require 'settings';
local ffi      = require 'ffi';

local default_settings = T{
    mpv    = '',       -- empty means search for mpv.exe automatically
    root   = (os.getenv('USERPROFILE') or 'C:') .. '\\Music',
    folder = '',       -- inside root; empty means the whole collection
    volume = 50,
};
local config = settings.load(default_settings);

settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then config = s; end
    settings.save();
end);

-- mpv listens on this Windows pipe for commands such as "playlist-next".
local PIPE = '\\\\.\\pipe\\ffxi-mybgm';

local playing    = false;  -- we started mpv
local game_muted = false;  -- what the game last reported
local mute_due   = nil;    -- os.clock() time to mute again after zoning
local retry      = false;  -- allow one correction if /mutebgm toggled the wrong way

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function send(command)
    local pipe = io.open(PIPE, 'wb');
    if (pipe == nil) then return false; end
    pipe:write(command, '\n');
    pipe:close();
    return true;
end

-------------------------------------------------------------------------------
-- The game's /mutebgm is an on/off switch, so track which way it is set.
-------------------------------------------------------------------------------
local function toggle_game_music()
    AshitaCore:GetChatManager():QueueCommand(1, '/mutebgm');
end

local function mute_game()
    if (game_muted) then return; end
    retry = true;
    toggle_game_music();
end

local function restore_game()
    mute_due, retry = nil, false;
    if (game_muted) then toggle_game_music(); end
end

ashita.events.register('text_in', 'text_in_cb', function (e)
    if (e.message:find('Background music:', 1, true) == nil) then return; end
    game_muted = e.message:find('Background music: muted', 1, true) ~= nil;
    -- We wanted silence but it came back on: switch once more.
    local correct = retry and not game_muted;
    retry = false;
    if (correct) then toggle_game_music(); end
end);

-- Zoning turns the game music back on.
ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id == 0x000A) then
        game_muted = false;
        if (playing) then mute_due = os.clock() + 8; end
    end
end);

ashita.events.register('d3d_present', 'present_cb', function ()
    if (mute_due == nil or os.clock() < mute_due) then return; end
    if (AshitaCore:GetMemoryManager():GetPlayer():GetIsZoning() ~= 0) then
        mute_due = os.clock() + 2;
        return;
    end
    mute_due = nil;
    mute_game();
end);

-------------------------------------------------------------------------------
-- Finding mpv: your saved path first, then PATH and the usual install places.
-------------------------------------------------------------------------------
local function find_mpv()
    if (config.mpv ~= '' and ashita.fs.exists(config.mpv)) then return config.mpv; end

    local folders = { };
    for folder in (os.getenv('PATH') or ''):gmatch('[^;]+') do
        table.insert(folders, (folder:gsub('"', ''):gsub('\\+$', '')));
    end
    local function add(variable, rest)
        local base = os.getenv(variable);
        if (base ~= nil) then table.insert(folders, base .. rest); end
    end
    add('ProgramData', '\\chocolatey\\lib\\mpvio.install\\tools');
    add('USERPROFILE', '\\scoop\\apps\\mpv\\current');
    add('ProgramW6432', '\\mpv');          -- 64-bit Program Files; the game itself is 32-bit
    add('ProgramW6432', '\\MPV Player');
    add('ProgramFiles', '\\mpv');
    add('LOCALAPPDATA', '\\Programs\\mpv');
    add('SystemDrive', '\\mpv');

    for _, folder in ipairs(folders) do
        local path = folder .. '\\mpv.exe';
        if (ashita.fs.exists(path)) then return path; end
    end
    return nil;
end

-------------------------------------------------------------------------------
-- Player
-------------------------------------------------------------------------------
local function start_player(mpv, path)
    local args = table.concat({
        '--no-config', '--no-video', '--no-terminal', '--force-window=no',
        '--shuffle', '--loop-playlist=inf',
        '--directory-mode=recursive', '--directory-filter-types=audio',
        ('--volume=%d'):fmt(config.volume),
        '--input-ipc-server=' .. PIPE,
        '"' .. path .. '"',
    }, ' ');
    ashita.misc.execute(mpv, args, 0);  -- 0 = hidden
end

-------------------------------------------------------------------------------
-- Short names: "/mybgm play rach" finds the folder "Rachmaninoff".
-------------------------------------------------------------------------------
pcall(ffi.cdef, [[
    typedef struct {
        uint32_t attributes;
        uint32_t times[6];
        uint32_t size_high, size_low, reserved0, reserved1;
        wchar_t  name[260];
        wchar_t  short_name[14];
    } mybgm_find_data;
    void* FindFirstFileW(const wchar_t* pattern, mybgm_find_data* data);
    int   FindNextFileW(void* handle, mybgm_find_data* data);
    int   FindClose(void* handle);
    int MultiByteToWideChar(unsigned int cp, unsigned long flags, const char* src, int srclen, wchar_t* dst, int dstlen);
    int WideCharToMultiByte(unsigned int cp, unsigned long flags, const wchar_t* src, int srclen, char* dst, int dstlen, const char* def, int* used);
]]);

local function to_wide(text)
    local n = ffi.C.MultiByteToWideChar(65001, 0, text, -1, nil, 0);
    local out = ffi.new('wchar_t[?]', n);
    ffi.C.MultiByteToWideChar(65001, 0, text, -1, out, n);
    return out;
end

local function to_utf8(w)
    local n = ffi.C.WideCharToMultiByte(65001, 0, w, -1, nil, 0, nil, nil);
    local out = ffi.new('char[?]', n);
    ffi.C.WideCharToMultiByte(65001, 0, w, -1, out, n, nil, nil);
    return ffi.string(out);
end

local function subfolders(path)
    local names = { };
    local data = ffi.new('mybgm_find_data');
    local handle = ffi.C.FindFirstFileW(to_wide(path .. '\\*'), data);
    if (handle ~= ffi.cast('void*', -1)) then
        repeat
            local name = to_utf8(data.name);
            if (bit.band(data.attributes, 0x10) ~= 0 and name:sub(1, 1) ~= '.') then table.insert(names, name); end
        until (ffi.C.FindNextFileW(handle, data) == 0);
        ffi.C.FindClose(handle);
    end
    table.sort(names, function (a, b) return a:lower() < b:lower(); end);
    return names;
end

-- Capitals, spaces and dashes do not matter when comparing names.
local function plain(text) return (text:lower():gsub('[%s%-_%.,]', '')); end

-- Turns what you typed into a folder inside your music folder.
-- Returns the real folder, or nil and the reason.
local function find_folder(typed)
    local found = '';
    for part in typed:gmatch('[^\\/]+') do
        local base = (found == '') and config.root or (config.root .. '\\' .. found);
        local names = subfolders(base);
        local want, exact, starts, inside = plain(part), { }, { }, { };
        for _, name in ipairs(names) do
            local have = plain(name);
            if (have == want) then table.insert(exact, name);
            elseif (have:sub(1, #want) == want) then table.insert(starts, name);
            elseif (have:find(want, 1, true) ~= nil) then table.insert(inside, name);
            end
        end
        local pick = (#exact > 0 and exact) or (#starts > 0 and starts) or inside;
        if (#pick == 0) then
            return nil, ('No folder in %s looks like "%s".'):fmt(base, part);
        elseif (#pick > 1 and #exact == 0) then
            local shown = { };
            for i = 1, math.min(#pick, 8) do shown[i] = pick[i]; end
            return nil, ('"%s" could be: %s%s. Type a bit more.'):fmt(part, table.concat(shown, ', '), #pick > 8 and ', ...' or '');
        end
        found = (found == '') and pick[1] or (found .. '\\' .. pick[1]);
    end
    return found;
end

local function play()
    local path = config.root;
    if (config.folder ~= '') then path = path .. '\\' .. config.folder; end
    path = path:gsub('\\+$', '');  -- a trailing backslash would swallow the closing quote

    local mpv = find_mpv();
    if (mpv == nil) then
        message('mpv was not found. Install it from https://mpv.io, or tell me where it is:');
        message('/mybgm mpv <full path to mpv.exe>');
        return;
    end
    if (not ashita.fs.exists(path)) then
        message('Folder not found: ' .. path .. ' - set your music folder with /mybgm folder <path>');
        return;
    end

    -- Close any player we already have, then start a fresh one.
    local delay = send('quit') and 1 or 0;
    playing = true;
    ashita.tasks.once(delay, function () start_player(mpv, path); end);
    mute_game();
    message('Shuffling ' .. path);
end

local function stop()
    send('quit');
    playing = false;
    restore_game();
end

local function help()
    message('/mybgm play [folder] - shuffle a folder inside your music folder ("all" for everything).');
    message('The start of a name is enough: /mybgm play rach');
    message('/mybgm next | prev | pause | stop | vol <0-100> | mute');
    message('/mybgm folder <path> - your music folder.  /mybgm mpv <path> - where mpv.exe is');
end

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/mybgm') then return; end
    e.blocked = true;

    local verb = (args[2] or ''):lower();
    if (verb == 'play') then
        if (#args >= 3) then
            local typed = table.concat(args, ' ', 3):gsub('"', '');
            local folder = '';
            if (typed:lower() ~= 'all') then
                local why;
                folder, why = find_folder(typed);
                if (folder == nil) then
                    message(why);
                    return;
                end
            end
            config.folder = folder;
            settings.save();
        end
        play();
    elseif (verb == 'next') then
        if (not send('playlist-next')) then message('Nothing is playing.'); end
    elseif (verb == 'prev') then
        if (not send('playlist-prev')) then message('Nothing is playing.'); end
    elseif (verb == 'pause') then
        if (not send('cycle pause')) then message('Nothing is playing.'); end
    elseif (verb == 'stop') then
        stop();
    elseif ((verb == 'vol' or verb == 'volume') and tonumber(args[3]) ~= nil) then
        config.volume = math.max(0, math.min(100, math.floor(tonumber(args[3]))));
        settings.save();
        send(('set volume %d'):fmt(config.volume));
        message(('Volume %d'):fmt(config.volume));
    elseif (verb == 'vol' or verb == 'volume') then
        message(('Volume is %d. Change it with /mybgm vol <0-100>.'):fmt(config.volume));
    elseif (verb == 'folder') then
        if (#args >= 3) then
            local root = table.concat(args, ' ', 3):gsub('"', '');
            root = root:gsub('\\+$', '');
            if (not ashita.fs.exists(root)) then
                message('Folder not found: ' .. root);
                return;
            end
            config.root, config.folder = root, '';
            settings.save();
        end
        message('Music folder: ' .. config.root);
    elseif (verb == 'mpv') then
        if (#args >= 3) then
            local path = table.concat(args, ' ', 3):gsub('"', '');
            if (not path:lower():match('mpv%.exe$') or not ashita.fs.exists(path)) then
                message('That is not an mpv.exe: ' .. path);
                return;
            end
            config.mpv = path;
            settings.save();
        end
        message('mpv: ' .. (find_mpv() or 'not found'));
    elseif (verb == 'mute') then
        -- For the rare case that the game music is on while yours plays.
        toggle_game_music();
    else
        help();
    end
end);

ashita.events.register('unload', 'unload_cb', function ()
    if (playing) then stop(); end
end);
