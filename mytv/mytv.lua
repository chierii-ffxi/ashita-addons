addon.name    = 'mytv';
addon.author  = 'chierii-ffxi';
addon.version = '0.11';
addon.desc    = 'Browse your videos in game and play them in an mpv window on top.';

require 'common';
local chat     = require 'chat';
local imgui    = require 'imgui';
local settings = require 'settings';
local ffi      = require 'ffi';

local default_settings = T{
    mpv          = '',        -- empty means search for mpv.exe automatically
    root         = (os.getenv('USERPROFILE') or 'C:') .. '\\Videos',
    size         = 25,        -- window width in percent of the screen
    corner       = '-40-40',  -- bottom right
    clickthrough = false,
    visible      = true,
    shouts       = false,     -- show game chat over the video
    shout_modes  = { 10, 11, 12 },  -- shout, yell, tell
};
local config = settings.load(default_settings);

settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then config = s; end
    settings.save();
end);

local PIPE   = '\\\\.\\pipe\\ffxi-mytv';
local MUSIC  = '\\\\.\\pipe\\ffxi-mybgm';  -- the mybgm addon's player, paused during videos
local HOME   = AshitaCore:GetInstallPath() .. 'config\\addons\\mytv\\';
local CONFIG = HOME .. 'mpv';              -- a private mpv folder: resume positions live here

local folder  = '';    -- folder being browsed, relative to root
local listing = nil;   -- cached contents of that folder
local shown_root = nil;  -- the video folder that browsing is relative to

local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

-------------------------------------------------------------------------------
-- Folder listing through the Unicode Windows calls, so any file name works.
-------------------------------------------------------------------------------
pcall(ffi.cdef, [[
    typedef struct {
        uint32_t attributes;
        uint32_t times[6];
        uint32_t size_high, size_low, reserved0, reserved1;
        wchar_t  name[260];
        wchar_t  short_name[14];
    } mytv_find_data;
    void* FindFirstFileW(const wchar_t* pattern, mytv_find_data* data);
    int   FindNextFileW(void* handle, mytv_find_data* data);
    int   FindClose(void* handle);
    int MultiByteToWideChar(unsigned int cp, unsigned long flags, const char* src, int srclen, wchar_t* dst, int dstlen);
    int WideCharToMultiByte(unsigned int cp, unsigned long flags, const wchar_t* src, int srclen, char* dst, int dstlen, const char* def, int* used);
]]);

local function to_wide(s)
    local n = ffi.C.MultiByteToWideChar(65001, 0, s, -1, nil, 0);
    local out = ffi.new('wchar_t[?]', n);
    ffi.C.MultiByteToWideChar(65001, 0, s, -1, out, n);
    return out;
end

local function to_utf8(w)
    local n = ffi.C.WideCharToMultiByte(65001, 0, w, -1, nil, 0, nil, nil);
    local out = ffi.new('char[?]', n);
    ffi.C.WideCharToMultiByte(65001, 0, w, -1, out, n, nil, nil);
    return ffi.string(out);
end

-- Game chat arrives in Shift-JIS; the player wants UTF-8.
local function sjis_to_utf8(s)
    local n = ffi.C.MultiByteToWideChar(932, 0, s, #s, nil, 0);
    if (n <= 0) then return s; end
    local wide = ffi.new('wchar_t[?]', n);
    ffi.C.MultiByteToWideChar(932, 0, s, #s, wide, n);
    local len = ffi.C.WideCharToMultiByte(65001, 0, wide, n, nil, 0, nil, nil);
    local out = ffi.new('char[?]', len);
    ffi.C.WideCharToMultiByte(65001, 0, wide, n, out, len, nil, nil);
    return ffi.string(out, len);
end

local VIDEO = { mkv = true, mp4 = true, m4v = true, avi = true, mov = true, webm = true, wmv = true, ts = true, mpg = true };

-- "Episode 2" sorts before "Episode 10".
local function natural(a, b)
    local function key(s) return (s:lower():gsub('%d+', function (d) return ('%010d'):fmt(tonumber(d)); end)); end
    return key(a) < key(b);
end

local function full(relative)
    if (relative == '') then return config.root; end
    return config.root .. '\\' .. relative;
end

local function list(relative)
    local dirs, files = { }, { };
    local data = ffi.new('mytv_find_data');
    local handle = ffi.C.FindFirstFileW(to_wide(full(relative) .. '\\*'), data);
    if (handle ~= ffi.cast('void*', -1)) then
        repeat
            local name = to_utf8(data.name);
            local first = name:sub(1, 1);
            if (first ~= '.' and first ~= '_') then
                if (bit.band(data.attributes, 0x10) ~= 0) then
                    table.insert(dirs, name);
                elseif (VIDEO[(name:match('%.([^.]+)$') or ''):lower()]) then
                    table.insert(files, name);
                end
            end
        until (ffi.C.FindNextFileW(handle, data) == 0);
        ffi.C.FindClose(handle);
    end
    table.sort(dirs, natural);
    table.sort(files, natural);
    return { dirs = dirs, files = files };
end

-------------------------------------------------------------------------------
-- Game music. /mutebgm is an on/off switch and zoning turns the music back on.
-- While mybgm is running it looks after the switch, so we keep our hands off.
-------------------------------------------------------------------------------
local playing    = false;  -- a video player of ours is open
local game_muted = false;  -- what the game last reported
local we_muted   = false;  -- so that we only undo our own muting
local checking   = false;  -- waiting for the answer to our /mutebgm
local mute_due   = nil;    -- os.clock() time to mute again after zoning
local alive_due  = 0;

local function toggle_game_music()
    AshitaCore:GetChatManager():QueueCommand(1, '/mutebgm');
end

local function mybgm_running()
    local pipe = io.open(MUSIC, 'wb');
    if (pipe == nil) then return false; end
    pipe:close();
    return true;
end

local function mute_game()
    if (game_muted or mybgm_running()) then return; end
    checking, we_muted = true, true;
    toggle_game_music();
end

local function restore_game()
    mute_due, checking = nil, false;
    if (we_muted and game_muted and not mybgm_running()) then toggle_game_music(); end
    we_muted = false;
end

ashita.events.register('text_in', 'text_in_cb', function (e)
    if (e.message:find('Background music:', 1, true) == nil) then return; end
    game_muted = e.message:find('Background music: muted', 1, true) ~= nil;
    if (not checking) then return; end
    checking = false;
    if (not game_muted) then  -- it was muted already: switch back, and leave it at that
        we_muted = false;
        toggle_game_music();
    end
end);

ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id == 0x000A) then
        game_muted = false;
        if (playing) then mute_due = os.clock() + 8; end
    end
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
local function send_to(pipe_name, lines)
    local pipe = io.open(pipe_name, 'wb');
    if (pipe == nil) then return false; end
    pipe:write(table.concat(lines, '\n'), '\n');
    pipe:close();
    return true;
end

local function send(...) return send_to(PIPE, { ... }); end

local function geometry() return ('%d%%%s'):fmt(config.size, config.corner); end

-- mpv runs this itself and notes the current video, so "Continue" is right
-- even after it moved on to the next episode.
local function prepare()
    ashita.fs.create_directory(HOME);
    ashita.fs.create_directory(CONFIG);
    ashita.fs.create_directory(CONFIG .. '\\scripts');
    local f = io.open(CONFIG .. '\\scripts\\last.lua', 'wb');
    if (f ~= nil) then
        f:write([[
mp.register_event('file-loaded', function ()
    local out = io.open(mp.command_native({ 'expand-path', '~~/last.txt' }), 'wb')
    if out then out:write(mp.get_property('path')) out:close() end
end)
]]);
        f:close();
    end

    -- The mybgm addon's music makes way while the video runs, and comes back
    -- while it is paused, however it was paused.
    f = io.open(CONFIG .. '\\scripts\\music.lua', 'wb');
    if (f ~= nil) then
        f:write([=[
mp.observe_property('pause', 'bool', function (_, paused)
    local pipe = io.open([[\\.\pipe\ffxi-mybgm]], 'wb')
    if pipe then
        pipe:write('set pause ', paused and 'no' or 'yes', '\n')
        pipe:close()
    end
end)
]=]);
        f:close();
    end

    -- Shows lines the addon puts in shouts.txt (time, tab, text) at the bottom
    -- of the video for a while, so town chat is not missed in full screen.
    f = io.open(CONFIG .. '\\scripts\\shouts.lua', 'wb');
    if (f ~= nil) then
        f:write([[
local overlay = mp.create_osd_overlay('ass-events')
local path = mp.command_native({ 'expand-path', '~~/shouts.txt' })
local SHOW, MAX = 20, 4
local last = nil
local function esc(s)
    return (s:gsub('\\', '\\\\'):gsub('{', '\\{'):gsub('}', '\\}'))
end
local function refresh()
    local f = io.open(path, 'rb')
    local lines = {}
    if f then
        local now = os.time()
        for line in f:lines() do
            local t, text = line:match('^(%d+)\t(.*)$')
            if t and now - tonumber(t) <= SHOW then lines[#lines + 1] = esc(text) end
        end
        f:close()
    end
    while #lines > MAX do table.remove(lines, 1) end
    local text = table.concat(lines, '\\N')
    if text == last then return end
    last = text
    if text == '' then
        overlay:remove()
    else
        overlay.data = '{\\an1\\pos(24,696)\\fs26\\bord2\\shad1\\1c&H80FFFF&\\3c&H000000&}' .. text
        overlay:update()
    end
end
mp.add_periodic_timer(0.5, refresh)
]]);
        f:close();
    end
    f = io.open(CONFIG .. '\\shouts.txt', 'wb');   -- start with no old lines
    if (f ~= nil) then f:close(); end
end

local function last_video()
    local f = io.open(CONFIG .. '\\last.txt', 'rb');
    if (f == nil) then return nil; end
    local path = f:read('*a');
    f:close();
    return (path ~= '') and path or nil;
end

local function start_mpv(mpv)
    prepare();
    local args = table.concat({
        '"--config-dir=' .. CONFIG .. '"',
        '--idle=yes', '--force-window=yes', '--no-terminal',
        '--no-border', '--ontop', '--focus-on=never',
        '--geometry=' .. geometry(),
        '--save-position-on-quit', '--sub-auto=fuzzy',
        '--input-cursor-passthrough=' .. (config.clickthrough and 'yes' or 'no'),
        '--input-ipc-server=' .. PIPE,
    }, ' ');
    ashita.misc.execute(mpv, args, 1);  -- 1 = show the window
end

-- Send once the player is listening; a new one needs a moment.
local function send_when_ready(lines, tries)
    if (send_to(PIPE, lines)) then
        playing = true;
        mute_game();
        return;
    end
    if (tries <= 0) then
        message('The video player did not start.');
        return;
    end
    ashita.tasks.once(0.5, function () send_when_ready(lines, tries - 1); end);
end

local function load_line(path, mode)
    -- "raw" stops mpv from reading $ in file names as a variable.
    return ('raw loadfile "%s" %s'):fmt((path:gsub('\\', '/')), mode);
end

-- Play one video and queue the ones after it in the same folder.
local function play(path)
    local mpv = find_mpv();
    if (mpv == nil) then
        message('mpv was not found. Install it from https://mpv.io, or tell me where it is:');
        message('/mytv mpv <full path to mpv.exe>');
        return;
    end

    local lines = { 'set pause no', load_line(path, 'replace') };
    local dir, name = path:match('^(.*)\\([^\\]+)$');
    if (dir ~= nil and dir:sub(1, #config.root) == config.root) then
        local found = false;
        for _, file in ipairs(list(dir:sub(#config.root + 2)).files) do
            if (found) then table.insert(lines, load_line(dir .. '\\' .. file, 'append')); end
            if (file == name) then found = true; end
        end
    end

    send_to(MUSIC, { 'set pause yes' });
    if (send('write-watch-later-config')) then
        send_to(PIPE, lines);
        playing = true;
        mute_game();
    else
        start_mpv(mpv);
        send_when_ready(lines, 20);
    end
end

-- Put things back once the video player is gone.
local function finished()
    playing = false;
    send_to(MUSIC, { 'set pause no' });
    restore_game();
end

local function stop()
    if (send('quit-watch-later') or playing) then finished(); end
end

local function resume()
    local path = last_video();
    if (path == nil) then
        message('Nothing to continue yet.');
        return;
    end
    play((path:gsub('/', '\\')));
end

local function place(size, corner)
    config.size, config.corner = size or config.size, corner or config.corner;
    settings.save();
    send(('set geometry "%s"'):fmt(geometry()));
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local row_width = 0;          -- how much of the current button row is used
local controls_height = 150;  -- measured each frame, so the file list gets the rest

-- Buttons wrap onto a new line when the window is too narrow.
local function button(label, action, first)
    local text_width = imgui.CalcTextSize(label);
    local width = text_width + 8;                  -- button padding
    local room = imgui.GetWindowWidth() - 28;      -- window padding
    if (not first and row_width + 8 + width <= room) then
        imgui.SameLine();
        row_width = row_width + 8 + width;
    else
        row_width = width;
    end
    if (imgui.Button(label)) then action(); end
end

-- The last video played is shown in yellow, and so are the folders leading to it.
local YELLOW = { 1.00, 0.85, 0.30, 1.00 };
local last_shown, last_due = '', 0;  -- read from disk once a second

local function comparable(path) return (path:gsub('/', '\\'):lower()); end

local function entry(label, yellow)
    if (yellow) then imgui.PushStyleColor(ImGuiCol_Text, YELLOW); end
    local clicked = imgui.Selectable(label);
    if (yellow) then imgui.PopStyleColor(1); end
    return clicked;
end

-- Each character has its own video folder, so it can change under us. Stay in
-- the same place if the new folder contains it, otherwise start at the top.
local function follow_root()
    if (shown_root == config.root) then return; end
    if (shown_root ~= nil) then
        local here = (folder == '') and shown_root or (shown_root .. '\\' .. folder);
        local root = config.root .. '\\';
        folder = (here:sub(1, #root):lower() == root:lower()) and here:sub(#root + 1) or '';
    end
    shown_root, listing, last_due = config.root, nil, 0;
end

local function draw_browser()
    follow_root();
    if (listing == nil) then listing = list(folder); end

    imgui.TextDisabled(folder == '' and config.root or folder);
    button('Up', function ()
        folder = folder:match('^(.*)\\[^\\]+$') or '';
        listing = nil;
    end, true);
    button('Refresh', function () listing = nil; end);
    button('Continue', resume);
    if (listing == nil) then return; end

    imgui.BeginChild('##files', { 0, -controls_height }, ImGuiChildFlags_Borders);
    local open_dir, open_file = nil, nil;
    if (os.clock() >= last_due) then
        last_due = os.clock() + 1;
        last_shown = comparable(last_video() or '');
    end
    local here = comparable(full(folder) .. '\\');
    for i, name in ipairs(listing.dirs) do
        local inside = here .. name:lower() .. '\\';
        if (entry(('[ %s ]##d%d'):fmt(name, i), last_shown:sub(1, #inside) == inside)) then open_dir = name; end
    end
    for i, name in ipairs(listing.files) do
        if (entry(('%s##f%d'):fmt(name, i), last_shown == here .. name:lower())) then open_file = name; end
    end
    imgui.EndChild();

    if (open_file ~= nil) then
        play(full(folder) .. '\\' .. open_file);
    elseif (open_dir ~= nil) then
        folder = (folder == '') and open_dir or (folder .. '\\' .. open_dir);
        listing = nil;
    end
end

local function draw_controls()
    button('Pause', function () send('cycle pause'); end, true);
    button('-10s', function () send('seek -10'); end);
    button('+30s', function () send('seek 30'); end);
    button('Skip OP', function () send('seek 85'); end);
    button('Prev', function () send('playlist-prev'); end);
    button('Next', function () send('playlist-next'); end);
    button('Stop', stop);

    button('Subtitles', function () send('cycle sub'); end, true);
    button('Audio', function () send('cycle audio'); end);
    button('Vol -', function () send('add volume -5'); end);
    button('Vol +', function () send('add volume 5'); end);

    button('Small', function () place(18); end, true);
    button('Medium', function () place(25); end);
    button('Large', function () place(40); end);
    button('Huge', function () place(50); end);

    button('Top left', function () place(nil, '+40+40'); end, true);
    button('Top right', function () place(nil, '-40+40'); end);
    button('Bottom left', function () place(nil, '+40-40'); end);
    button('Bottom right', function () place(nil, '-40-40'); end);

    local box = { config.clickthrough };
    if (imgui.Checkbox('Click through video', box)) then
        config.clickthrough = box[1];
        settings.save();
        send('set input-cursor-passthrough ' .. (box[1] and 'yes' or 'no'));
    end
end

ashita.events.register('d3d_present', 'present_cb', function ()
    -- Closed with its own window (q or Alt+F4)? Then clean up.
    if (playing and os.clock() >= alive_due) then
        alive_due = os.clock() + 2;
        if (not send('')) then finished(); end
    end
    if (mute_due ~= nil and os.clock() >= mute_due) then
        if (AshitaCore:GetMemoryManager():GetPlayer():GetIsZoning() ~= 0) then
            mute_due = os.clock() + 2;
        else
            mute_due = nil;
            mute_game();
        end
    end

    if (not config.visible) then return; end

    local is_open = { true };
    -- Same theme as the checklist addon.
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
        { ImGuiCol_ChildBg,        { 0.09, 0.11, 0.15, 1.00 } },  -- file list
    };
    for _, c in ipairs(colors) do imgui.PushStyleColor(c[1], c[2]); end
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 10);
    imgui.PushStyleVar(ImGuiStyleVar_FrameRounding, 5);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 14, 12 });
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, { 8, 6 });
    imgui.SetNextWindowSize({ 460, 600 }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSizeConstraints({ 260, 320 }, { FLT_MAX, FLT_MAX });
    if (imgui.Begin('My TV', is_open, ImGuiWindowFlags_None)) then
        draw_browser();
        local top = imgui.GetCursorPosY();
        imgui.Separator();
        draw_controls();
        controls_height = imgui.GetCursorPosY() - top + 6;
    end
    imgui.End();
    imgui.PopStyleVar(4);
    imgui.PopStyleColor(#colors);

    if (not is_open[1]) then
        config.visible = false;
        settings.save();
    end
end);

-- One line for the chat overlay.
local function add_shout(text)
    local f = io.open(CONFIG .. '\\shouts.txt', 'ab');
    if (f == nil) then return; end
    f:write(('%d\t%s\n'):fmt(os.time(), text));
    f:close();
end

local COMMANDS = {
    pause    = function () send('cycle pause'); end,
    next     = function () send('playlist-next'); end,
    prev     = function () send('playlist-prev'); end,
    stop     = stop,
    continue = resume,
};

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/mytv') then return; end
    e.blocked = true;

    local verb = (args[2] or ''):lower();
    local rest = (#args >= 3) and table.concat(args, ' ', 3):gsub('"', '') or nil;
    local action = COMMANDS[verb];
    if (verb == 'folder') then
        if (rest ~= nil) then
            local root = rest:gsub('\\+$', '');
            if (not ashita.fs.exists(root)) then
                message('Folder not found: ' .. root);
                return;
            end
            config.root, folder, listing, shown_root = root, '', nil, nil;
            settings.save();
        end
        message('Video folder: ' .. config.root);
    elseif (verb == 'mpv') then
        if (rest ~= nil) then
            if (not rest:lower():match('mpv%.exe$') or not ashita.fs.exists(rest)) then
                message('That is not an mpv.exe: ' .. rest);
                return;
            end
            config.mpv = rest;
            settings.save();
        end
        message('mpv: ' .. (find_mpv() or 'not found'));
    elseif (verb == 'shouts') then
        local sub = (args[3] or ''):lower();
        if (sub == 'modes') then
            local modes = {};
            for i = 4, #args do
                local m = tonumber(args[i]);
                if (m ~= nil) then modes[#modes + 1] = m; end
            end
            if (#modes > 0) then config.shout_modes = modes; settings.save(); end
            message('Chat modes shown: ' .. table.concat(config.shout_modes, ' ') .. '  (10 shout, 11 yell, 12 tell, 9 say, 13 party, 14 linkshell)');
        elseif (sub == 'test') then
            add_shout('Test: this is how shouts look over the video.');
        else
            if (sub == 'on') then config.shouts = true;
            elseif (sub == 'off') then config.shouts = false;
            else config.shouts = not config.shouts; end
            settings.save();
            message('Chat over video: ' .. (config.shouts and 'on' or 'off') .. '. Modes: ' .. table.concat(config.shout_modes, ' '));
            if (config.shouts and not playing) then message('It shows while a video is playing.'); end
        end
    elseif (action ~= nil) then
        action();
    elseif (#args == 1) then
        config.visible = not config.visible;
        listing = nil;
        settings.save();
    else
        message('/mytv shows or hides the window. Also: /mytv continue | pause | next | prev | stop');
        message('/mytv folder <path> - your video folder.  /mytv mpv <path> - where mpv.exe is');
        message('/mytv shouts [on|off|test|modes <n> ...] - show game chat over the video');
    end
end);

-- Game chat for the video overlay.

local function wanted(mode)
    for _, m in ipairs(config.shout_modes) do
        if (m == mode) then return true; end
    end
    return false;
end

ashita.events.register('text_in', 'text_in_cb', function (e)
    if (not config.shouts or not playing or e.injected) then return; end
    local mode = bit.band(e.mode, 0xFF);
    if (not wanted(mode)) then return; end
    -- Turn auto-translate codes into words first, then drop colour and prompt codes.
    local ok, parsed = pcall(function ()
        return AshitaCore:GetChatManager():ParseAutoTranslate(e.message, true);
    end);
    local text = ok and parsed or e.message;
    text = text:gsub('[\30\31\127].', ''):gsub('\239\39', '['):gsub('\239\40', ']');
    text = text:gsub('[%c]', ' '):gsub('%s+$', '');
    if (text ~= '') then add_shout(sjis_to_utf8(text)); end
end);

ashita.events.register('unload', 'unload_cb', function ()
    stop();
end);
