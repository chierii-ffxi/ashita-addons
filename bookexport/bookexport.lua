addon.name    = 'bookexport';
addon.author  = 'chierii-ffxi';
addon.version = '0.5';
addon.desc    = 'Writes your macro books and equipment sets to Markdown files. Read only.';

-- File layouts as documented by Hamham-Fenrir (print_equipset / print_macrobook).

require 'common';
local chat     = require 'chat';
local settings = require 'settings';
local ffi      = require 'ffi';

-------------------------------------------------------------------------------
-- The game stores text as Shift-JIS. Convert it to UTF-8 for the output files.
-------------------------------------------------------------------------------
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

-------------------------------------------------------------------------------
-- Reading
-------------------------------------------------------------------------------
local default_settings = T{
    root   = 'C:\\Program Files (x86)\\PlayOnline\\SquareEnix\\FINAL FANTASY XI\\USER\\',
    folder = '',  -- your character's folder inside USER
};
local config = settings.load(default_settings);

settings.register('settings', 'settings_update', function (s)
    if (s ~= nil) then config = s; end
    settings.save();
end);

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

-- Text up to the first zero byte. Anything after it is leftover from an older
-- entry. Auto-translate codes (FD .. .. .. .. FD) may contain zeros themselves.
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
                -- The game wraps auto-translate phrases in two special bracket characters.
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

-------------------------------------------------------------------------------
-- Equipment sets: es0.dat to es9.dat, 20 sets each.
-------------------------------------------------------------------------------
local SLOTS = {
    'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Body', 'Hands', 'Legs',
    'Feet', 'Neck', 'Waist', 'Ear1', 'Ear2', 'Ring1', 'Ring2', 'Back',
};

local function gear_sets(dir)
    local out, total = { }, 0;
    for file = 0, 9 do
        local data = read_file(('%ses%d.dat'):fmt(dir, file));
        for set = 0, 19 do
            local start = 25 + set * 80;  -- 24 byte header, 80 bytes per set
            if (data ~= nil and #data >= start + 79) then
                local lines = { };
                for slot = 1, 16 do
                    local p = start + 16 + (slot - 1) * 4;
                    local storage, _, lo, hi = data:byte(p, p + 3);
                    local id = lo + hi * 256;
                    if (storage ~= 0 and id ~= 0) then
                        table.insert(lines, ('| %s | %s |'):fmt(SLOTS[slot], item_name(id):gsub('|', '\\|')));
                    end
                end
                if (#lines > 0) then
                    total = total + 1;
                    local title = decode(data:sub(start, start + 15));
                    table.insert(out, ('## Equipset %d%s'):fmt(file * 20 + set + 1, title ~= '' and (': ' .. title) or ''));
                    table.insert(out, '');
                    table.insert(out, '| Slot | Item |');
                    table.insert(out, '|---|---|');
                    for _, l in ipairs(lines) do table.insert(out, l); end
                    table.insert(out, '');
                end
            end
        end
    end
    return out, total;
end

-------------------------------------------------------------------------------
-- Macros: mcr.dat, mcr1.dat to mcr399.dat. 10 files per book, 20 macros each.
-- Book names: mcr.ttl (books 1-20) and mcr_2.ttl (books 21-40).
-------------------------------------------------------------------------------
local function book_names(dir)
    local names = { };
    for n, file in ipairs({ 'mcr.ttl', 'mcr_2.ttl' }) do
        local data = read_file(dir .. file);
        for i = 0, 19 do
            local start = 25 + i * 16;
            if (data ~= nil and #data >= start + 15) then
                names[(n - 1) * 20 + i + 1] = decode(data:sub(start, start + 15));
            end
        end
    end
    return names;
end

-- Markdown cannot color text, so each line starts with a colored square by command.
-- The squares are stored as control characters (1-7) and swapped in when writing,
-- because the Shift-JIS to UTF-8 conversion would garble real emoji.
local KIND = {
    ['/magic'] = '\1', ['/ma'] = '\1', ['/nin'] = '\1', ['/song'] = '\1', ['/ninjutsu'] = '\1',
    ['/jobability'] = '\2', ['/ja'] = '\2', ['/pet'] = '\2', ['/range'] = '\2', ['/ra'] = '\2',
    ['/weaponskill'] = '\3', ['/ws'] = '\3',
    ['/equipset'] = '\4', ['/equip'] = '\4', ['/lockstyle'] = '\4', ['/lockstyleset'] = '\4',
    ['/party'] = '\5', ['/p'] = '\5', ['/echo'] = '\5', ['/linkshell'] = '\5', ['/l'] = '\5',
    ['/linkshell2'] = '\5', ['/l2'] = '\5', ['/say'] = '\5', ['/s'] = '\5', ['/tell'] = '\5',
    ['/t'] = '\5', ['/shout'] = '\5', ['/sh'] = '\5', ['/yell'] = '\5', ['/em'] = '\5', ['/emote'] = '\5',
    ['/item'] = '\6',
};
local MARKS = { ['\1'] = '🟦', ['\2'] = '🟨', ['\3'] = '🟧', ['\4'] = '🟩', ['\5'] = '🟪', ['\6'] = '🟫', ['\7'] = '⬜' };

local function cell(line)
    local command = (line:match('^{?(/%w+)') or ''):lower();
    local mark = KIND[command] or '\7';
    local text = line:gsub('|', '\\|');
    local fence = text:find('`', 1, true) and '``' or '`';
    return mark .. ' ' .. fence .. text .. fence;
end

-- Heading link as GitHub and VS Code build it: lower case, punctuation removed, spaces to hyphens.
local function slug(text)
    return (text:lower():gsub('[^%w%s_-]', ''):gsub('%s', '-'));
end

local function macros(dir)
    local out, total, names, current, jump = { }, 0, book_names(dir), 0, { };
    for num = 0, 399 do
        local data = read_file(('%smcr%s.dat'):fmt(dir, num == 0 and '' or tostring(num)));
        if (data ~= nil) then
            local book, page, rows = math.floor(num / 10) + 1, num % 10 + 1, { };
            for m = 0, 19 do
                local start = 29 + m * 380;  -- 28 byte header, 380 bytes per macro
                if (#data >= start + 373) then
                    local title = decode(data:sub(start + 366, start + 373));
                    local lines = { };
                    for n = 0, 5 do
                        local line = decode(data:sub(start + n * 61, start + n * 61 + 60));
                        if (line ~= '') then table.insert(lines, cell(line)); end
                    end
                    if (title ~= '' or #lines > 0) then
                        total = total + 1;
                        local key = (m < 10) and 'Ctrl' or 'Alt';
                        table.insert(rows, ('| %s %d | **%s** | %s |'):fmt(key, (m % 10 + 1) % 10,
                            title == '' and '-' or title:gsub('|', '\\|'), table.concat(lines, '<br>')));
                    end
                end
            end
            if (#rows > 0) then
                if (book ~= current) then
                    current = book;
                    local name = names[book] or '';
                    local heading = ('Book %d%s'):fmt(book, name ~= '' and (': ' .. name) or '');
                    table.insert(jump, ('[%s](#%s)'):fmt(name ~= '' and name or heading, slug(heading)));
                    table.insert(out, '# ' .. heading);
                    table.insert(out, '');
                end
                table.insert(out, ('## Macro set %d'):fmt(page));
                table.insert(out, '');
                table.insert(out, '| Key | Macro | Lines |');
                table.insert(out, '|---|---|---|');
                for _, row in ipairs(rows) do table.insert(out, row); end
                table.insert(out, '');
            end
        end
    end
    if (#jump > 0) then
        table.insert(out, 1, '**Jump to:** ' .. table.concat(jump, ' | '));
        table.insert(out, 2, '');
    end
    return out, total;
end

-------------------------------------------------------------------------------
-- Output
-------------------------------------------------------------------------------
local function message(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function write_file(path, heading, lines, legend)
    local f = io.open(path, 'wb');
    if (f == nil) then return false; end
    f:write('\239\187\191');  -- UTF-8 marker, so Notepad shows Japanese text
    -- No date inside, so unchanged exports make no Git diff.
    f:write(heading, '\n\n');
    if (legend) then f:write(legend, '\n\n'); end
    for _, line in ipairs(lines) do f:write((to_utf8(line):gsub('[\1-\7]', MARKS)), '\n'); end
    f:close();
    return true;
end

local function export()
    if (config.folder == '') then
        message('First tell me your character folder: /bookexport folder <name inside USER>');
        return;
    end
    local dir = config.root .. config.folder .. '\\';
    local gear, gear_total = gear_sets(dir);
    local book, book_total = macros(dir);
    if (gear_total == 0 and book_total == 0) then
        message('Found nothing in ' .. dir);
        return;
    end

    local base = AshitaCore:GetInstallPath() .. 'config\\addons\\bookexport\\';
    ashita.fs.create_directory(base);
    local out = base .. config.folder .. '_';
    if (write_file(out .. 'gearsets.md', '# Equipment sets', gear) and write_file(out .. 'macros.md', '# Macro books', book, '🟦 spell · 🟨 ability · 🟧 weapon skill · 🟩 gear · 🟪 chat or echo · 🟫 item · ⬜ other')) then
        message(('Wrote %d gear sets and %d macros to %s'):fmt(gear_total, book_total, base));
    else
        message('Could not write to ' .. base);
    end
end

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/bookexport') then return; end
    e.blocked = true;

    if (#args >= 3 and args[2] == 'folder') then
        config.folder = args[3];
        settings.save();
        message('Character folder set to ' .. config.folder);
    end
    export();
end);
