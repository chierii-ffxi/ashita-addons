addon.name    = 'bookexport';
addon.author  = 'chierii-ffxi';
addon.version = '0.7';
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
    local out, total, filled = { }, 0, { };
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
                    filled[file * 20 + set + 1] = title;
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
    return out, total, filled;
end

-------------------------------------------------------------------------------
-- Checks. "used" collects the equipsets that any macro calls.
-------------------------------------------------------------------------------
local function check_line(line, filled, used)
    local found = { };
    if (not line:match('^{?/')) then
        table.insert(found, 'No command at the start, so the game would say this line in chat');
    end
    local _, quotes = line:gsub('"', '');
    if (quotes % 2 == 1) then
        table.insert(found, 'A quotation mark is missing');
    end
    local target = line:match('^{?/equipset}?%s+(%S+)');
    if (target ~= nil) then
        local n = tonumber(target);
        if (n == nil) then
            table.insert(found, 'The equipset number is not a number');
        else
            used[n] = true;
            if (filled[n] == nil) then
                table.insert(found, ('Equipset %d is empty'):fmt(n));
            end
        end
    end
    return found;
end

local function report(problems, filled, used)
    local out = { };
    table.insert(out, '## Problems in macros');
    table.insert(out, '');
    if (#problems == 0) then
        table.insert(out, 'None found.');
    else
        table.insert(out, '| Where | Macro | Line | Problem |');
        table.insert(out, '|---|---|---|---|');
        for _, row in ipairs(problems) do table.insert(out, row); end
    end
    table.insert(out, '');
    table.insert(out, '## Equipsets no macro calls');
    table.insert(out, '');
    table.insert(out, 'Not necessarily a mistake: you may use these from the menu.');
    table.insert(out, '');
    local numbers = { };
    for n in pairs(filled) do
        if (not used[n]) then table.insert(numbers, n); end
    end
    table.sort(numbers);
    if (#numbers == 0) then table.insert(out, 'None.'); end
    for _, n in ipairs(numbers) do
        table.insert(out, ('- Equipset %d: %s'):fmt(n, filled[n]));
    end
    return out;
end

-------------------------------------------------------------------------------
-- Strict mode: style warnings. There is no rulebook, so the way you write a
-- command most often counts as correct.
-------------------------------------------------------------------------------
local ALIAS = { ['/ma'] = '/magic', ['/ja'] = '/jobability', ['/ws'] = '/weaponskill', ['/p'] = '/party' };

local function command_of(line)
    local written = line:match('^({?/%w+}?)');
    if (written == nil) then return nil; end
    written = written:lower();
    local name = written:gsub('[{}]', '');
    return written, ALIAS[name] or name;
end

local function equipset_of(line)
    local n = tonumber(line:match('^{?/equipset}?%s+(%d+)'));
    if (n == nil) then return nil; end
    local label = line:match('echo}?%s+(.-)%s*$');
    return n, label, line:find('echo', 1, true) ~= nil;
end

local function most_common(counts)
    local best, top = nil, 0;
    for text, count in pairs(counts) do
        if (count > top or (count == top and text < best)) then best, top = text, count; end
    end
    return best;
end

local function tally(t, key, value)
    t[key] = t[key] or { };
    t[key][value] = (t[key][value] or 0) + 1;
end

-- "seen" holds one entry per macro: { where, title, lines }.
local function style_report(seen)
    local forms, labels = { }, { };
    for _, macro in ipairs(seen) do
        for _, line in ipairs(macro.lines) do
            local written, group = command_of(line);
            if (written ~= nil) then tally(forms, group, written); end
            local n, label = equipset_of(line);
            if (n ~= nil and label ~= nil) then tally(labels, n, label); end
        end
    end

    local rows, spelling, no_echo, other_label = { }, 0, 0, 0;
    for _, macro in ipairs(seen) do
        local notes = { };
        for i, line in ipairs(macro.lines) do
            local written, group = command_of(line);
            if (written ~= nil) then
                local usual = most_common(forms[group]);
                if (written ~= usual) then
                    spelling = spelling + 1;
                    table.insert(notes, ('line %d: `%s`, you mostly write `%s`'):fmt(i, written, usual));
                end
            end
            local n, label, echoes = equipset_of(line);
            if (n ~= nil and not echoes) then
                no_echo = no_echo + 1;
                table.insert(notes, ('line %d: equipset %d has no echo'):fmt(i, n));
            elseif (n ~= nil and label ~= nil and label ~= most_common(labels[n])) then
                other_label = other_label + 1;
                table.insert(notes, ('line %d: equipset %d says `%s`, mostly `%s`'):fmt(
                    i, n, (label:gsub('|', '\\|')), (most_common(labels[n]):gsub('|', '\\|'))));
            end
        end
        if (#notes > 0) then
            table.insert(rows, ('| %s | %s | %s |'):fmt(macro.where, (macro.title:gsub('|', '\\|')), table.concat(notes, '<br>')));
        end
    end

    local out = {
        '', '## Style warnings (strict)', '',
        '| Rule | Lines |', '|---|---|',
        ('| Command written differently from usual | %d |'):fmt(spelling),
        ('| /equipset without echo | %d |'):fmt(no_echo),
        ('| Same equipset, different echo text | %d |'):fmt(other_label),
        '',
    };
    if (#rows > 0) then
        table.insert(out, '| Where | Macro | Warnings |');
        table.insert(out, '|---|---|---|');
        for _, row in ipairs(rows) do table.insert(out, row); end
    end
    return out, spelling + no_echo + other_label;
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

local function macros(dir, filled)
    local problems, used, seen = { }, { }, { };
    local out, total, names, current, jump = { }, 0, book_names(dir), 0, { };
    for num = 0, 399 do
        local data = read_file(('%smcr%s.dat'):fmt(dir, num == 0 and '' or tostring(num)));
        if (data ~= nil) then
            local book, page, rows = math.floor(num / 10) + 1, num % 10 + 1, { };
            for m = 0, 19 do
                local start = 29 + m * 380;  -- 28 byte header, 380 bytes per macro
                if (#data >= start + 373) then
                    local title = decode(data:sub(start + 366, start + 373));
                    local lines, texts = { }, { };
                    for n = 0, 5 do
                        local line = decode(data:sub(start + n * 61, start + n * 61 + 60));
                        if (line ~= '') then
                            table.insert(lines, cell(line));
                            table.insert(texts, line);
                            for _, problem in ipairs(check_line(line, filled, used)) do
                                local book_name = names[book] or '';
                                table.insert(problems, ('| %s, set %d, %s %d | %s | %s | %s |'):fmt(
                                    book_name ~= '' and book_name or ('Book ' .. book), page,
                                    (m < 10) and 'Ctrl' or 'Alt', (m % 10 + 1) % 10,
                                    (title:gsub('|', '\\|')), cell(line), problem));
                            end
                        end
                    end
                    if (title ~= '' or #lines > 0) then
                        total = total + 1;
                        local book_name = names[book] or '';
                        table.insert(seen, {
                            where = ('%s, set %d, %s %d'):fmt(book_name ~= '' and book_name or ('Book ' .. book), page,
                                (m < 10) and 'Ctrl' or 'Alt', (m % 10 + 1) % 10),
                            title = title,
                            lines = texts,
                        });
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
    return out, total, report(problems, filled, used), #problems, seen;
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

local function export(strict)
    if (config.folder == '') then
        message('First tell me your character folder: /bookexport folder <name inside USER>');
        return;
    end
    local dir = config.root .. config.folder .. '\\';
    local gear, gear_total, filled = gear_sets(dir);
    local book, book_total, checks, problem_total, seen = macros(dir, filled);
    if (gear_total == 0 and book_total == 0) then
        message('Found nothing in ' .. dir);
        return;
    end

    local warning_total = 0;
    if (strict) then
        local style, count = style_report(seen);
        warning_total = count;
        for _, line in ipairs(style) do table.insert(checks, line); end
    end

    local base = AshitaCore:GetInstallPath() .. 'config\\addons\\bookexport\\';
    ashita.fs.create_directory(base);
    local out = base .. config.folder .. '_';
    if (write_file(out .. 'gearsets.md', '# Equipment sets', gear) and write_file(out .. 'macros.md', '# Macro books', book, '🟦 spell · 🟨 ability · 🟧 weapon skill · 🟩 gear · 🟪 chat or echo · 🟫 item · ⬜ other')
        and write_file(out .. 'check.md', '# Macro and gear check', checks)) then
        message(('Wrote %d gear sets and %d macros to %s'):fmt(gear_total, book_total, base));
        message(('Check: %d problem(s) found, see %s_check.md'):fmt(problem_total, config.folder));
        if (strict) then message(('Strict: %d style warning(s).'):fmt(warning_total)); end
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
    export(args[2] == 'strict');
end);
