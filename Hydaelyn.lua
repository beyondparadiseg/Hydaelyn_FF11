_addon.name = 'Hydaelyn'
_addon.author = 'Rain'
_addon.version = '3.19.0'
_addon.commands = {'hydaelyn', 'hy', 'tb'}

-- FFXIV-style hotbars, Tab targeting and cast bar for Windower 4.
--   Keys are set in data/keys.lua (1-0 = row 1, Shift = row 2, Ctrl = row 3, Alt = row 4).
--   Tab / Shift+Tab = next / previous enemy, in front of you first.
--   Bars switch by job: data/jobs/RDM_WHM.lua, RDM.lua, or data/bars.lua.
--   Target bar shows HP, claim, distance, what the mob is readying, its debuffs and buffs.
--   Everything hides while zoning and during cutscenes.
--   Job gauge with SP ready, cooldown list, enemy cast bar and damage numbers.
--   //hy edit opens the in-game editor. //hy help lists commands.

require('tables')
require('strings')
require('pack')
local texts   = require('texts')
local images  = require('images')

-- Windower draws things in the order they were made, so to bring a window to the
-- front we remake it. These hooks note what each window makes.
-- Text always draws above pictures in Windower, so text from a window behind
-- (or the hotbar) would show through the window in front. We hide any text that
-- sits under a window in front of it, and show it again when it's uncovered.
local LAYER = {capture = nil,
               all = setmetatable({}, {__mode = 'k'}),    -- every text box
               want = setmetatable({}, {__mode = 'k'}),   -- what its owner asked for (shown or not)
               cov = setmetatable({}, {__mode = 'k'}),    -- hidden by us because it's covered
               owner = setmetatable({}, {__mode = 'k'})}  -- which window made it
do
    local tnew, inew = texts.new, images.new
    local tshow, thide, tvis, tdestroy = texts.show, texts.hide, texts.visible, texts.destroy
    LAYER.tshow, LAYER.thide = tshow, thide
    LAYER.tvis = tvis
    local function show(t) LAYER.want[t] = true if not LAYER.cov[t] then tshow(t) end end
    local function hide(t) LAYER.want[t] = false thide(t) end
    texts.new = function(...)
        local o = tnew(...)
        LAYER.all[o] = true
        LAYER.want[o] = tvis(o) and true or false
        -- put show/hide on the box itself so every t:show() / t:hide() comes through here
        if type(o) == 'table' then rawset(o, 'show', show) rawset(o, 'hide', hide) end
        if LAYER.capture then table.insert(LAYER.capture, o) end
        return o
    end
    texts.show, texts.hide = show, hide
    texts.destroy = function(t) LAYER.all[t], LAYER.want[t], LAYER.cov[t], LAYER.owner[t] = nil, nil, nil, nil return tdestroy(t) end
    images.new = function(...) local o = inew(...) if LAYER.capture then table.insert(LAYER.capture, o) end return o end
end
local packets = require('packets')
local config  = require('config')
local res     = require('resources')

-- fixed values live in one table (Lua allows only 200 top-level locals)
local C = {}

C.MAX_BARS = 10   -- bars of actions per job file
C.MAX_ROWS = 5    -- bars that can be on screen at once

local defaults = {
    pos     = {x = 400, y = 700},   -- old setting, used to seed bar 1
    bar1    = {x = 400, y = 700},
    bar2    = {x = 400, y = 652},
    bar3    = {x = 400, y = 604},
    bar4    = {x = 400, y = 556},
    bar5    = {x = 400, y = 508},
    row1 = 1, row2 = 2, row3 = 3, row4 = 4, row5 = 5,  -- which bar each row shows
    shown   = 1,      -- how many rows are on screen (1-5)
    locked  = false,  -- true hides the drag grips
    moved_v14 = false,
    icons   = true,   -- false = text buttons
    icon_size = 40,
    names   = true,   -- short name under each icon
    sub_bars = true,  -- each main/sub job pair gets its own bars file
    name_size = 9,    -- font size of the names
    game_icons = true, -- use FFXI's own status/item icons when it can
    spacing = 78,     -- pixels between text buttons
    range   = 25,     -- max tab-target distance (yalms)
    tab_mode = 'front',  -- 'front' = only enemies in front of you (nearest first), 'nearest' = anywhere
    front_angle = 50,    -- degrees each side of where you face that count as "in view"
    cooldowns = true, -- dark icon + seconds while recasting
    dim     = true,   -- gray out when you can't use it, red when out of range
    reminders = true, -- glow when a self buff on the bar is missing
    castbar = true,
    cast    = {x = 560, y = 560},
    cast_w  = 260,
    target  = true,   -- FFXIV-style target bar
    esc_clear = true, -- Escape also drops targets that Tab picked
    tab_unlock = true, -- release the lock-on that Tab's targeting can turn on
    tgt     = {x = 760, y = 70},
    tgt_w   = 300,
    editor  = {x = 60, y = 150},
    options = {x = 480, y = 150},
    items   = {x = 520, y = 150},  -- item search window
    charwin = {x = 560, y = 150},  -- character window
    mountwin = {x = 600, y = 150}, -- mount guide
    journalwin = {x = 640, y = 150}, -- journal (story, quests, tracked)
    tracker = {x = 1500, y = 300},   -- on-screen list of tracked quests
    quest_tracker = true,
    theme   = 'dark',
    timerswin = {x = 560, y = 160}, currencywin = {x = 600, y = 160}, emoteswin = {x = 640, y = 160},
    craftwin = {x = 680, y = 160}, teleportwin = {x = 720, y = 160}, placeswin = {x = 760, y = 160},
    warn_hp = 30,                     -- low HP warning below this % (0 = off)
    warn_buffs = 'Refresh,Haste',     -- buffs to warn about before they wear off ('' = off)
    exp_bar = true,
    menu_bar = true,                  -- FFXIV-style menu buttons
    menubar = {x = 1180, y = 1032},
    my_status = true,                 -- your own buffs/debuffs with timers
    mystat  = {x = 1400, y = 60},
    pet_bar = true,                   -- pet commands, shown only with a pet out
    petbar  = {x = 600, y = 880},
    -- FFXIV-style experience bar
    expbar  = {x = 760, y = 1040},
    exp_w   = 400,  -- 'dark' (FFXIV style) or 'blue' (FFXI style)
    jr_closed = {},   -- quest areas folded shut in the Journal
    radar   = {x = 1500, y = 560},  -- Find radar for a quest or mission start
    map_size = 300,
    facing_flip = false, -- if your arrow on the map turns the wrong way, //hy map flip                  -- Find box size when a map picture is shown
    xivparty_icons = true,  -- use icons/jobIcons and icons/buffIcons when they're there
    queue   = true,   -- press during a cast: fires when the cast ends
    queue_delay = 2.5, -- seconds after the cast before the queued action goes
    ws_helper = true, -- WS glow at 1000 TP, cyan glow for skillchain partners
    enemy_list = true,
    enemy   = {x = 1150, y = 200},
    focus_bar = true,
    hide_my_name = false, -- uses the Nameless addon (installed separately)
    smart_heal = true, -- party-cursor heals/buffs go to your party target, else you (like FFXIV)
    focus   = {x = 760, y = 175},
    job_gauge = true, -- small job gauge + SP (1-hour) ready, like FFXIV's job gauges and Limit Break
    gauge   = {x = 150, y = 520},
    cd_list = true,   -- list of everything on recast
    cdlist  = {x = 1150, y = 520},
    flytext = true,   -- floating damage and heal numbers
    mob_castbar = true, -- progress bar under the target bar when a mob casts or readies a move
    combat_fade = true, -- hotbars go see-through out of combat
    fade_alpha = 30,    -- how visible faded hotbars are (percent)
    macro_wait = 2,   -- seconds between actions when the editor builds a macro
    effects = {x = 0, y = 0, own = false}, -- debuff/buff icons: own = moved away from the target bar
}
local settings = config.load(defaults)

-- colors for the two looks. Dark = FFXIV's dark windows with gold trim; blue = FFXI's menus.
C.THEMES = {
    dark = {bg = {24, 24, 26}, search = {10, 10, 12}, hl = {92, 80, 52}, tab_on = {96, 84, 54}, tab_on_text = {255, 228, 160},
            tab_off = {34, 34, 36}, tab_off_text = {185, 185, 185}, button = {52, 52, 55}, close = {66, 60, 50},
            focus = {44, 34, 50}, accent = {230, 200, 130}, panel = 'panel_dark.png'},
    blue = {bg = {16, 28, 72}, search = {8, 14, 36}, hl = {80, 110, 190}, tab_on = {95, 125, 205}, tab_on_text = {255, 235, 150},
            tab_off = {30, 44, 92}, tab_off_text = {190, 200, 230}, button = {45, 65, 130}, close = {60, 80, 150},
            focus = {40, 20, 60}, accent = {255, 225, 130}, panel = 'panel.png'},
}
C.TH = C.THEMES[settings.theme] or C.THEMES.dark
function C.col(name) local c = C.TH[name] return c[1], c[2], c[3] end
C.PANEL = C.TH.panel

C.SLOTS = 10
C.DIK_LSHIFT, C.DIK_RSHIFT = 42, 54
C.DIK_LCTRL,  C.DIK_RCTRL = 29, 157
C.DIK_LALT,   C.DIK_RALT = 56, 184

local shift, ctrl, alt = false, false, false
local held = {}
local bars = {}
local rows = {}       -- rows[r] = {grip, slots, icons, frames, glows, cds, names}
local visible = false
local tip = nil       -- tooltip box
local apply_visible   -- shows or hides everything; defined with show/hide below
local wall = {t = 0}  -- seconds since load, advanced by the main loop
local qstate = {casting = false, cmd = nil, b = nil, i = nil}   -- action queue
local resonance = {}  -- resonance[mob id] = {props = {...}, at = wall.t}, for skillchains
local item_counts = {} -- item_counts[item id] = how many you carry
local hide_user = false -- hide-UI key
local focus_id = nil  -- focus target's mob id
local typing = nil    -- 'editor' or 'options' while you type in a search box

local function copy(t)
    local r = {}
    for k, v in pairs(t) do r[k] = type(v) == 'table' and copy(v) or v end
    return r
end

local base_style = {
    pos   = {x = 0, y = 0},
    bg    = {alpha = 180, red = 20, green = 22, blue = 32},
    text  = {size = 10, font = 'Consolas', red = 255, green = 255, blue = 255,
             stroke = {width = 1, alpha = 200}},
    padding = 6,
    flags = {draggable = false},
}

local function new_box(str, pad)
    local s = copy(base_style)
    if pad then s.padding = pad end
    return texts.new(str or '', s)
end

local function msg(s) windower.add_to_chat(207, '[Hydaelyn] ' .. s) end

---------------------------------------------------------------- bars files
-- Lookup order (first file found wins):
--   data/<Character>/<MAIN>_<SUB>.lua
--   data/<Character>/<MAIN>.lua
--   data/jobs/<MAIN>_<SUB>.lua
--   data/jobs/<MAIN>.lua
--   data/bars.lua
C.DATA = windower.addon_path .. 'data/'
local job = {main = nil, sub = nil, name = nil}
local active_file = nil

local function short(path) return path:sub(#windower.addon_path + 1) end

local function update_job_from_player()
    local p = windower.ffxi.get_player()
    if not p then return end
    job.name = p.name
    job.main = p.main_job
    job.sub  = p.sub_job
end

local function job_tag()
    if not job.main then return nil end
    return job.sub and (job.main .. '_' .. job.sub) or job.main
end

local function candidates()
    local list = {}
    local m, s, n = job.main, job.sub, job.name
    if m then
        if n then
            if s then list[#list + 1] = C.DATA .. n .. '/' .. m .. '_' .. s .. '.lua' end
            list[#list + 1] = C.DATA .. n .. '/' .. m .. '.lua'
        end
        if s then list[#list + 1] = C.DATA .. 'jobs/' .. m .. '_' .. s .. '.lua' end
        list[#list + 1] = C.DATA .. 'jobs/' .. m .. '.lua'
    end
    list[#list + 1] = C.DATA .. 'bars.lua'
    return list
end

local function load_bars(quiet)
    for _, path in ipairs(candidates()) do
        if windower.file_exists(path) then
            local fn, err = loadfile(path)
            if not fn then msg('Could not read ' .. short(path) .. ': ' .. tostring(err)) return end
            local ok, result = pcall(fn)
            if ok and type(result) == 'table' then
                bars = result
                -- own bars per sub job: no MAIN_SUB file yet, so start one from these bars
                local m, sj = job.main, job.sub
                if settings.sub_bars and m and sj and not path:find(m .. '_' .. sj .. '.lua', 1, true)
                   and path ~= C.DATA .. 'bars.lua' then
                    local dir = path:match('^(.*/)')
                    local new = dir .. m .. '_' .. sj .. '.lua'
                    local src = fn and io.open(path, 'r')
                    local text = src and src:read('*a')
                    if src then src:close() end
                    local out = text and io.open(new, 'w')
                    if out then
                        out:write(text) out:close()
                        msg('Made bars for ' .. m .. '/' .. sj .. ' (copy of ' .. short(path) .. ')')
                        path = new
                    end
                end
                if active_file ~= path and not quiet then msg('Using ' .. short(path)) end
                active_file = path
            else
                msg('Error in ' .. short(path) .. ': ' .. tostring(result))
            end
            return
        end
    end
    bars = {}
    msg('No bars file found.')
end

local function lua_str(s)
    return "'" .. tostring(s):gsub('\\', '\\\\'):gsub("'", "\\'") .. "'"
end

local function serialize(b)
    local names = {'1-0', 'Shift + 1-0', 'Ctrl + 1-0'}
    local L = {'-- Hydaelyn bars for ' .. (job_tag() or '?') .. ' (saved by the editor)',
               '-- Edit here or with //hy edit, then //hy reload', 'return {'}
    local top = 3
    for bi = 1, C.MAX_BARS do
        for _, sl in ipairs(b[bi] or {}) do if sl and sl.cmd then top = math.max(top, bi) end end
    end
    for bi = 1, top do
        L[#L + 1] = '    -- Bar ' .. bi .. (names[bi] and (': ' .. names[bi]) or '')
        L[#L + 1] = '    {'
        local bar = b[bi] or {}
        for i = 1, C.SLOTS do
            local s = bar[i]
            if s and s.cmd then
                L[#L + 1] = '        {label = ' .. lua_str(s.label or '') .. ', cmd = ' .. lua_str(s.cmd) ..
                    (s.icon and (', icon = ' .. lua_str(s.icon)) or '') .. '},'
            else
                L[#L + 1] = '        {},'
            end
        end
        L[#L + 1] = '    },'
    end
    L[#L + 1] = '}'
    return table.concat(L, '\n') .. '\n'
end

-- Where edits are saved: the file in use, unless that is the shared
-- default, in which case a new data/jobs/<MAIN>.lua is made.
local function save_target()
    if active_file and active_file ~= C.DATA .. 'bars.lua' then return active_file end
    if not job.main then return nil end
    return C.DATA .. 'jobs/' .. job.main .. '.lua'
end

function C.bar_name(b) return tostring(b) end

local function save_bars()
    local path = save_target()
    if not path then msg('Log in first.') return false end
    local dir = path:match('^(.*/)')
    if dir and not windower.dir_exists(dir) then windower.create_dir(dir) end
    local f = io.open(path, 'w')
    if not f then msg('Could not write ' .. short(path)) return false end
    f:write(serialize(bars))
    f:close()
    if active_file ~= path then msg('Saved to ' .. short(path)) end
    active_file = path
    return true
end

-- //hy new [char]  copies the current bars into a new file for this job
local function new_job_file(for_char)
    local tag = job_tag()
    if not tag then msg('Log in first.') return end
    local dir = for_char and (C.DATA .. job.name .. '/') or (C.DATA .. 'jobs/')
    local path = dir .. tag .. '.lua'
    if windower.file_exists(path) then msg(short(path) .. ' already exists.') return end
    if not windower.dir_exists(dir) then windower.create_dir(dir) end
    local out = io.open(path, 'w')
    if not out then msg('Could not write ' .. short(path)) return end
    out:write(serialize(bars))
    out:close()
    msg('Made ' .. short(path) .. '. Edit it, then //hy reload')
    load_bars()
end

---------------------------------------------------------------- editor state
local editor = {
    open     = false,
    cat      = 'All',
    filter   = nil,
    scroll   = 0,
    list     = {},       -- {name, label, cmd, kind, level}
    selected = nil,      -- index into list
}


---------------------------------------------------------------- rows and pages
local function bar_pos(r) return settings['bar' .. r] end

local function shown_count()
    local n = tonumber(settings.shown) or 1
    if n < 1 then n = 1 elseif n > C.MAX_ROWS then n = C.MAX_ROWS end
    return n
end

-- the bar a row shows when no modifier is held (its "page")
local function row_base(r)
    local b = tonumber(settings['row' .. r]) or r
    if b < 1 or b > C.MAX_BARS then b = r end
    return b
end

-- row whose bar shows while a modifier is held: Shift = 2, Ctrl = 3, Alt = 4
local function modifier_row()
    if ctrl then return 3 elseif shift then return 2 elseif alt then return 4 end
end

-- Which bar a row on screen is showing right now.
local function row_bar(r)
    if r == 1 and not editor.open then
        local m = modifier_row()
        if m and m > shown_count() then return row_base(m) end
    end
    return row_base(r)
end

local function ensure_bar(b)
    bars[b] = bars[b] or {}
    for i = 1, C.SLOTS do bars[b][i] = bars[b][i] or {} end
end

---------------------------------------------------------------- icons
-- Order: custom PNG > FFXI's own icon (status / item) > built-in drawn icon.
C.ICON_DIR = windower.addon_path .. 'icons/'
C.GAME_DIR = C.ICON_DIR .. 'ffxi/'
C.ELEMENT_ICON = {[0]='fire', [1]='ice', [2]='wind', [3]='earth',
                      [4]='thunder', [5]='water', [6]='light', [7]='dark'}
C.SKILL_ICON = {[32]='light', [33]='cure', [34]='enhance', [35]='enfeeble', [37]='dark'}
local icon_cache = {}
local res_cache = {}

local function find_res(kind, name)
    local key = kind .. '|' .. name
    if res_cache[key] ~= nil then return res_cache[key] or nil end
    for _, v in pairs(res[kind]) do
        if v.en == name then res_cache[key] = v return v end
    end
    res_cache[key] = false
end

-- FFXI icon reader: uses the icon_extractor.lua that ships with
-- equipviewer (or Buffed) on this PC. It reads the game's own DAT files.
local extractor = nil
local extractor_tried = false
local function get_extractor()
    if extractor_tried then return extractor end
    extractor_tried = true
    local base = windower.windower_path .. 'addons/'
    for _, rel in ipairs({'equipviewer/icon_extractor.lua', 'Buffed/icon_extractor.lua',
                          'buffed/icon_extractor.lua', 'libs/icon_extractor.lua'}) do
        local path = base .. rel
        if windower.file_exists(path) then
            local ok, lib = pcall(dofile, path)
            if ok and type(lib) == 'table' and lib.buff_by_id then
                extractor = lib
                return lib
            end
        end
    end
    msg('FFXI icons: no icon reader found. Install equipviewer in the Windower launcher (it does not need to be loaded).')
    return nil
end

local queue, queued, working = {}, {}, false
local refresh -- set later

local function run_queue()
    if working then return end
    working = true
    coroutine.schedule(function()
        local lib = get_extractor()
        if lib and not windower.dir_exists(C.GAME_DIR) then windower.create_dir(C.GAME_DIR) end
        while #queue > 0 do
            local job_ = table.remove(queue, 1)
            if lib and not windower.file_exists(job_.path) then
                -- called directly (not in pcall): the reader yields while it writes
                working = false
                if job_.kind == 'buff' then lib.buff_by_id(job_.id, job_.path)
                else lib.item_by_id(job_.id, job_.path) end
                working = true
            end
        end
        working = false
        icon_cache = {}
        if refresh then refresh() end
    end, 0)
end

-- Optional icon packs in Hydaelyn's own icons folder:
--   icons/jobIcons/<job>.png (plus bg.png and frame.png) - job emblems
--   icons/buffIcons/<buff id>.png - status icons
C.XIVP_DIR = C.ICON_DIR
C.xivp_cache = {}
function C.xivp_icon(folder, name)
    if not settings.xivparty_icons or name == nil then return nil end
    local key = folder .. '/' .. tostring(name)
    local hit = C.xivp_cache[key]
    if hit == nil then
        local path = C.XIVP_DIR .. key .. '.png'
        hit = windower.file_exists(path) and path or false
        C.xivp_cache[key] = hit
    end
    return hit or nil
end

-- returns a path if the FFXI icon is ready, else queues it and returns nil
local function game_icon(kind, id)
    if kind == 'buff' and id then
        local xp = C.xivp_icon('buffIcons', id)
        if xp then return xp end
    end
    if not settings.game_icons or not id then return nil end
    local path = C.GAME_DIR .. kind .. '_' .. id .. '.bmp'
    if windower.file_exists(path) then return path end
    if not queued[path] then
        queued[path] = true
        queue[#queue + 1] = {kind = kind, id = id, path = path}
        run_queue()
    end
    return nil
end

-- icons/custom/map.lua lets any file name be used:  return { ['Cure IV'] = 'my_cure.png' }
local icon_map = nil
local function load_icon_map()
    icon_map = {}
    local path = C.ICON_DIR .. 'custom/map.lua'
    if not windower.file_exists(path) then return end
    local fn = loadfile(path)
    local ok, t = false, nil
    if fn then ok, t = pcall(fn) end
    if ok and type(t) == 'table' then
        for k, v in pairs(t) do icon_map[tostring(k):lower()] = v end
    else
        msg('Could not read icons/custom/map.lua')
    end
end

-- "Cure IV" -> "Cure", "Curaga II" -> "Curaga", "Refresh 2" -> "Refresh"
local function base_name(name)
    local b = name:gsub('%s+[IVX]+$', ''):gsub('%s+%d+$', '')
    return b
end

local function custom_icon(name)
    if not icon_map then load_icon_map() end
    local dir = C.ICON_DIR .. 'custom/'
    for _, key in ipairs({name, base_name(name)}) do
        local f = icon_map[key:lower()]
        if f and windower.file_exists(dir .. f) then return dir .. f end
    end
    for _, key in ipairs({name, base_name(name)}) do
        for _, ext in ipairs({'.png', '.bmp'}) do
            if windower.file_exists(dir .. key .. ext) then return dir .. key .. ext end
        end
    end
    return nil
end

local function icon_for(slot)
    if not slot or not slot.cmd then return C.ICON_DIR .. 'empty.png' end
    local cmd = slot.cmd
    local ckey = cmd .. '|' .. (slot.icon or '')
    if icon_cache[ckey] then return icon_cache[ckey] end
    local path

    -- 1. icon = 'file.png' in the bars file
    if slot.icon then
        if windower.file_exists(C.ICON_DIR .. 'custom/' .. slot.icon) then path = C.ICON_DIR .. 'custom/' .. slot.icon
        elseif windower.file_exists(C.ICON_DIR .. slot.icon) then path = C.ICON_DIR .. slot.icon end
    end

    -- 2. icons/custom: map.lua, then <Name>.png, then <Name without tier>.png
    local name = cmd:match('"(.-)"')
    if not path and name then path = custom_icon(name) end

    -- 3. FFXI's own icon, then 4. built-in drawn icon
    if not path then
        local kind = 'basic'
        if name then
            local sp = find_res('spells', name)
            if sp then
                path = game_icon('buff', sp.status)
                if sp.type == 'Trust' then kind = 'trust'
                elseif C.SKILL_ICON[sp.skill] then kind = C.SKILL_ICON[sp.skill]
                else kind = C.ELEMENT_ICON[sp.element] or (sp.type == 'BlackMagic' and 'dark' or 'light') end
            else
                local ja = find_res('job_abilities', name)
                if ja then
                    path = game_icon('buff', ja.status)
                    kind = (ja.prefix == '/pet') and 'pet' or 'ability'
                elseif find_res('weapon_skills', name) then
                    kind = 'ws'
                elseif cmd:find('^/item') or cmd:find('^/equip') then
                    local it = find_res('items', name)
                    path = it and game_icon('item', it.id)
                end
            end
        elseif cmd:find('^/heal') then kind = 'heal'
        end
        if not path and kind == 'basic' then
            if cmd:find('^/mount') or cmd:find('^/dismount') or cmd:find('^//hy mount') then kind = 'mount'
            elseif cmd:find(' motion$') then kind = 'emote'
            elseif cmd:find('^//gs equip') or cmd:find('^/equipset') or cmd:find('^/lockstyle') then kind = 'gear' end
        end
        -- Hydaelyn menu buttons (Journal, Map...) use the menu bar pictures
        if not path and C.MENU_ICON and C.MENU_ICON[cmd] then
            path = C.ICON_DIR .. 'menu/' .. C.MENU_ICON[cmd] .. '.png'
        end
        -- Mount Roulette can have its own picture: icons/custom/Mount Roulette.png
        if not path and cmd:find('^//hy mount random') and windower.file_exists(C.ICON_DIR .. 'custom/Mount Roulette.png') then
            path = C.ICON_DIR .. 'custom/Mount Roulette.png'
        end
        -- icons/custom/<kind>.png replaces a built-in icon (e.g. custom/mount.png)
        if not path and windower.file_exists(C.ICON_DIR .. 'custom/' .. kind .. '.png') then
            path = C.ICON_DIR .. 'custom/' .. kind .. '.png'
        end
        path = path or (C.ICON_DIR .. kind .. '.png')
    end
    -- only cache final answers, not ones still waiting on the FFXI icon
    if not queued[path] then icon_cache[ckey] = path end
    return path
end

---------------------------------------------------------------- key bindings (data/keys.lua)
C.DIK_NAME = {
    [2]='1', [3]='2', [4]='3', [5]='4', [6]='5', [7]='6', [8]='7', [9]='8', [10]='9', [11]='0',
    [12]='minus', [13]='equals', [15]='tab',
    [16]='q', [17]='w', [18]='e', [19]='r', [20]='t', [21]='y', [22]='u', [23]='i', [24]='o', [25]='p',
    [26]='[', [27]=']', [30]='a', [31]='s', [32]='d', [33]='f', [34]='g', [35]='h', [36]='j', [37]='k',
    [38]='l', [39]=';', [40]="'", [41]='`', [43]='\\', [44]='z', [45]='x', [46]='c', [47]='v', [48]='b',
    [49]='n', [50]='m', [51]=',', [52]='.', [53]='/',
    [59]='f1', [60]='f2', [61]='f3', [62]='f4', [63]='f5', [64]='f6', [65]='f7', [66]='f8',
    [67]='f9', [68]='f10', [87]='f11', [88]='f12',
    [71]='num7', [72]='num8', [73]='num9', [75]='num4', [76]='num5', [77]='num6',
    [79]='num1', [80]='num2', [81]='num3', [82]='num0',
    [70]='scrolllock', [199]='home', [201]='pageup', [207]='end', [209]='pagedown', [210]='insert', [211]='delete',
}

C.KEYS_PATH = C.DATA .. 'keys.lua'
local keymap = {}           -- 'shift+1' -> action table
local key_of_row = {}       -- key_of_row[r][i] = 'shift+1'
local key_of_bar = {}       -- key_of_bar[b][i] = 'q'

local function default_keys_text()
    local L = {
        '-- Hydaelyn key bindings. Edit, save, then //hy reload',
        '-- Keys: 1-0, a-z, f1-f12, tab, minus, equals, pageup, pagedown, home, end,',
        '--       insert, delete, num0-num9, [ ] ; \' ` , . /',
        "-- Put ctrl+, alt+ or shift+ in front: 'shift+1', 'ctrl+alt+q'",
        '-- What a key can do:',
        "--   'row 1 slot 3'  = slot 3 of whatever bar row 1 is showing",
        "--   'bar 6 slot 2'  = slot 2 of bar 6, always",
        "--   'target next' / 'target prev' / 'target clear' (drops your target, same as Escape)",
        "--   'page up' / 'page down'  = flip row 1 to the next / previous bar",
        "--   'editor'  = open or close the Hydaelyn editor",
        "--   'options' = open or close the Hydaelyn options window",
        "--   'focus' = make your target the focus target (again to clear), 'focus target' = target it",
        "--   'hide ui' = hide or show all Hydaelyn windows",
        "--   '/ja \"Provoke\" <t>'  = any game command,  '//hy edit' = any Windower command",
        '-- Letters stop working for typing only while chat is closed.',
        '-- If you move with WASD in FFXI, do not bind w a s d.',
        'return {',
    }
    local keys = {'1','2','3','4','5','6','7','8','9','0'}
    for r, mod in ipairs({'', 'shift+', 'ctrl+', 'alt+'}) do
        for i, k in ipairs(keys) do
            L[#L + 1] = string.format("    [%-10s] = 'row %d slot %d',", "'" .. mod .. k .. "'", r, i)
        end
    end
    L[#L + 1] = "    ['tab']       = 'target next',"
    L[#L + 1] = "    ['shift+tab'] = 'target prev',"
    L[#L + 1] = "    ['pageup']    = 'page up',"
    L[#L + 1] = "    ['pagedown']  = 'page down',"
    L[#L + 1] = "    ['u']         = 'editor',"
    L[#L + 1] = "    ['o']         = 'options',"
    L[#L + 1] = "    ['f']         = 'focus',"
    L[#L + 1] = "    ['shift+f']   = 'focus target',"
    L[#L + 1] = "    ['scrolllock'] = 'hide ui',"
    L[#L + 1] = "    ['i']         = 'items',"
    L[#L + 1] = "    ['c']         = 'character',"
    L[#L + 1] = "    ['m']         = 'mounts',"
    L[#L + 1] = "    ['j']         = 'journal',"
    L[#L + 1] = '}'
    return table.concat(L, '\n') .. '\n'
end

-- 'Shift+Ctrl+Q' -> 'ctrl+shift+q'
local function norm_combo(s)
    local mods, key = {}, nil
    for part in tostring(s):lower():gmatch('[^+]+') do
        part = part:gsub('^%s+', ''):gsub('%s+$', '')
        if part == 'ctrl' or part == 'control' then mods.ctrl = true
        elseif part == 'alt' then mods.alt = true
        elseif part == 'shift' then mods.shift = true
        else key = part end
    end
    if tostring(s):sub(-2) == '++' then key = '+' end
    if not key then return nil end
    return (mods.ctrl and 'ctrl+' or '') .. (mods.alt and 'alt+' or '') .. (mods.shift and 'shift+' or '') .. key
end

local function parse_action(v)
    if type(v) ~= 'string' then return nil end
    local s = v:gsub('^%s+', ''):gsub('%s+$', '')
    local low = s:lower()
    local r, i = low:match('^row%s*(%d+)%s+slot%s*(%d+)$')
    if r then return {kind = 'row', row = tonumber(r), slot = tonumber(i)} end
    local b, j = low:match('^bar%s*(%d+)%s+slot%s*(%d+)$')
    if b then return {kind = 'bar', bar = tonumber(b), slot = tonumber(j)} end
    if low == 'target next' then return {kind = 'target', dir = 1} end
    if low == 'target prev' or low == 'target previous' then return {kind = 'target', dir = -1} end
    if low == 'target clear' or low == 'target none' then return {kind = 'untarget'} end
    if low == 'page up' or low == 'page next' then return {kind = 'page', dir = 1} end
    if low == 'page down' or low == 'page prev' then return {kind = 'page', dir = -1} end
    if low == 'editor' or low == 'edit' then return {kind = 'editor'} end
    if low == 'options' or low == 'settings' then return {kind = 'options'} end
    if low == 'focus' or low == 'focus set' then return {kind = 'focus'} end
    if low == 'focus target' or low == 'target focus' then return {kind = 'focustarget'} end
    if low == 'hide ui' or low == 'hideui' then return {kind = 'hideui'} end
    if low == 'items' or low == 'item search' then return {kind = 'items'} end
    if low == 'character' or low == 'char' then return {kind = 'char'} end
    if low == 'mounts' or low == 'mount' then return {kind = 'mounts'} end
    if low == 'journal' or low == 'quests' then return {kind = 'journal'} end
    if low == 'map' or low == 'my map' then return {kind = 'cmd', cmd = '//hy map'} end
    if low == 'timers' then return {kind = 'cmd', cmd = '//hy timers'} end
    if low == 'currency' then return {kind = 'cmd', cmd = '//hy currency'} end
    if low == 'emotes' then return {kind = 'cmd', cmd = '//hy emotes'} end
    if low == 'crafting' or low == 'crafting log' then return {kind = 'cmd', cmd = '//hy craft'} end
    if low == 'teleport' then return {kind = 'cmd', cmd = '//hy teleport'} end
    if low == 'places' then return {kind = 'cmd', cmd = '//hy places'} end
    if low == 'countdown' then return {kind = 'cmd', cmd = '//hy countdown 10'} end
    if s:sub(1, 1) == '/' then return {kind = 'cmd', cmd = s} end
    return nil
end

local function rebuild_key_index()
    key_of_row, key_of_bar = {}, {}
    for combo, act in pairs(keymap) do
        if act.kind == 'row' then
            key_of_row[act.row] = key_of_row[act.row] or {}
            if not key_of_row[act.row][act.slot] or #combo < #key_of_row[act.row][act.slot] then
                key_of_row[act.row][act.slot] = combo
            end
        elseif act.kind == 'bar' then
            key_of_bar[act.bar] = key_of_bar[act.bar] or {}
            if not key_of_bar[act.bar][act.slot] or #combo < #key_of_bar[act.bar][act.slot] then
                key_of_bar[act.bar][act.slot] = combo
            end
        end
    end
end

local function load_keys()
    if not windower.file_exists(C.KEYS_PATH) then
        local f = io.open(C.KEYS_PATH, 'w')
        if f then f:write(default_keys_text()) f:close() end
    end
    keymap, key_of_row, key_of_bar = {}, {}, {}
    local fn, err = loadfile(C.KEYS_PATH)
    local ok, t = false, nil
    if fn then ok, t = pcall(fn) end
    if not ok or type(t) ~= 'table' then
        msg('Problem in data/keys.lua: ' .. tostring(err or t) .. ' (using no keys)')
        return
    end
    for k, v in pairs(t) do
        local combo, act = norm_combo(k), parse_action(v)
        if combo and act then
            act.src = v
            keymap[combo] = act
        elseif combo then
            msg('keys.lua: did not understand "' .. tostring(v) .. '" for ' .. combo)
        end
    end
    rebuild_key_index()
end

-- write keymap back to data/keys.lua (used by the Options window)
local function save_keys()
    local L = {}
    for line in default_keys_text():gmatch('[^\n]+') do
        if line == 'return {' then break end
        L[#L + 1] = line
    end
    L[#L + 1] = 'return {'
    local combos = {}
    for combo in pairs(keymap) do combos[#combos + 1] = combo end
    table.sort(combos, function(a, b)
        local sa, sb = keymap[a].src:lower(), keymap[b].src:lower()
        if sa ~= sb then return sa < sb end
        return a < b
    end)
    for _, combo in ipairs(combos) do
        local src = keymap[combo].src:gsub('\\', '\\\\'):gsub("'", "\\'")
        local key = combo:gsub('\\', '\\\\'):gsub("'", "\\'")
        L[#L + 1] = string.format("    [%-12s] = '%s',", "'" .. key .. "'", src)
    end
    L[#L + 1] = '}'
    local f = io.open(C.KEYS_PATH, 'w')
    if not f then msg('Could not write data/keys.lua') return end
    f:write(table.concat(L, '\n') .. '\n')
    f:close()
end

-- give newer windows their default key once, if nothing uses that key or action yet.
-- If you remove one later it stays removed (remembered in settings.keys_added).
C.NEW_KEYS = {{'i', 'items'}, {'c', 'character'}, {'m', 'mounts'}, {'j', 'journal'},
              {'shift+m', 'map'}, {'shift+t', 'timers'}, {'shift+c', 'currency'}, {'shift+e', 'emotes'}}
function C.add_new_keys()
    settings.keys_added = settings.keys_added or {}
    local changed, added = false, {}
    for _, nk in ipairs(C.NEW_KEYS) do
        local combo, src = nk[1], nk[2]
        if not settings.keys_added[src] then
            local bound = false
            for _, a in pairs(keymap) do if a.src and a.src:lower() == src then bound = true end end
            if not bound and not keymap[combo] then
                local act = parse_action(src)
                if act then
                    act.src = src
                    keymap[combo] = act
                    changed = true
                    added[#added + 1] = combo:upper() .. ' = ' .. src
                end
            end
            settings.keys_added[src] = true
        end
    end
    if changed then
        rebuild_key_index()
        save_keys()
        msg('New keys: ' .. table.concat(added, ', ') .. ' (change them in Options > Keys)')
    end
    config.save(settings)
end

-- short text for a key combo: 'shift+1' -> 'S1', 'ctrl+alt+q' -> 'CAQ'
C.KEY_SHORT = {scrolllock = 'SL', pageup = 'PU', pagedown = 'PD', home = 'Hm', ['end'] = 'End', insert = 'Ins',
                   delete = 'Del', minus = '-', equals = '=', tab = 'Tab'}
local function pretty_key(combo)
    if not combo then return '' end
    local mods = (combo:find('ctrl+', 1, true) and 'C' or '') .. (combo:find('alt+', 1, true) and 'A' or '') ..
                 (combo:find('shift+', 1, true) and 'S' or '')
    local key = combo:match('([^+]+)$') or ''
    key = C.KEY_SHORT[key] or key:gsub('^num', 'N'):upper()
    return mods .. key
end

-- key shown on row r, slot i (row r is showing bar b)
local function slot_key(r, b, i)
    if b == row_base(r) and key_of_row[r] and key_of_row[r][i] then
        return pretty_key(key_of_row[r][i])
    end
    for rr = 1, C.MAX_ROWS do
        if row_base(rr) == b and key_of_row[rr] and key_of_row[rr][i] then
            return pretty_key(key_of_row[rr][i])
        end
    end
    if key_of_bar[b] and key_of_bar[b][i] then return pretty_key(key_of_bar[b][i]) end
    return ''
end

---------------------------------------------------------------- trust roles (data/trusts.lua)
C.TRUST_ROLE_ORDER = {Tank = 1, Melee = 2, Ranged = 3, Caster = 4, Healer = 5, Support = 6, Special = 7}
C.TRUST_ROLE_SHORT = {Tank = 'Tank', Melee = 'Melee', Ranged = 'Range', Caster = 'Nuke',
                          Healer = 'Heal', Support = 'Supp', Special = 'Spec'}
local trusts = {}

local function load_trusts()
    trusts = {}
    local path = C.DATA .. 'trusts.lua'
    if not windower.file_exists(path) then return end
    local fn = loadfile(path)
    local ok, t = false, nil
    if fn then ok, t = pcall(fn) end
    if ok and type(t) == 'table' then trusts = t else msg('Could not read data/trusts.lua') end
end

-- {role, main, sub} for a trust name, or nil
local function trust_info(name) return name and trusts[name] end

-- short text like "Tank PLD" for the editor list
local function trust_tag(name)
    local t = trust_info(name)
    if not t then return 'Trust' end
    return (C.TRUST_ROLE_SHORT[t[1]] or t[1]) .. ((t[2] ~= '') and (' ' .. t[2]) or '')
end

---------------------------------------------------------------- what a slot does
C.SPELL_PREFIX = {['/ma'] = true, ['/magic'] = true, ['/song'] = true, ['/so'] = true,
                      ['/ninjutsu'] = true, ['/nin'] = true, ['/blue'] = true}
C.JA_PREFIX = {['/ja'] = true, ['/jobability'] = true, ['/pet'] = true}
C.WS_PREFIX = {['/ws'] = true, ['/weaponskill'] = true}
C.ITEM_PREFIX = {['/item'] = true}
local info_cache = {}

local function slot_info(cmd)
    local c = info_cache[cmd]
    if c ~= nil then return c or nil end
    local prefix = (cmd:match('^(/%a+)') or ''):lower()
    local name = cmd:match('"(.-)"')
    local tg = (cmd:match('<(%w+)>') or ''):lower()
    local info = false
    if name then
        local r
        if C.SPELL_PREFIX[prefix] then
            r = find_res('spells', name)
            if r then info = {kind = 'spell', res = r, recast_id = r.recast_id or r.id, mp = r.mp_cost or 0} end
        elseif C.JA_PREFIX[prefix] then
            r = find_res('job_abilities', name)
            if r then info = {kind = (prefix == '/pet') and 'pet' or 'ja', res = r, recast_id = r.recast_id,
                              mp = r.mp_cost or 0, tp = r.tp_cost or 0} end
        elseif C.WS_PREFIX[prefix] then
            r = find_res('weapon_skills', name)
            if r then
                info = {kind = 'ws', res = r, sc = {}}
                for _, k in ipairs({'skillchain_a', 'skillchain_b', 'skillchain_c'}) do
                    if r[k] and r[k] ~= '' then info.sc[#info.sc + 1] = r[k] end
                end
            end
        elseif C.ITEM_PREFIX[prefix] then
            r = find_res('items', name)
            if r then info = {kind = 'item', res = r, id = r.id} end
        end
        if info then
            local tgs = r.targets or {}
            info.name = name
            info.status = r.status
            info.enemy = tgs.Enemy and (tg == 't' or tg == 'bt' or tg == 'stnpc') or false
            info.self_buff = r.status and info.kind ~= 'ws' and not tgs.Enemy and
                             (tg == 'me' or (tgs.Self and not tgs.Party and not tgs.Ally)) or false
        end
    end
    info_cache[cmd] = info
    return info or nil
end

---------------------------------------------------------------- hotbar drawing
local function slot_step()
    if not settings.icons then return settings.spacing end
    if settings.names then
        return math.max(settings.icon_size + 6, math.floor(8 * settings.name_size * 0.75) + 6)
    end
    return settings.icon_size + 6
end

local slot_state = {}   -- last cooldown/dim/glow state per row:slot, to skip redraws

local function slot_x(r, i)
    local p = bar_pos(r)
    local step = slot_step()
    local x = p.x + (i - 1) * step
    if settings.icons then x = x + math.floor((step - 6 - settings.icon_size) / 2) end
    return x, p.y
end

local function draw_row(r)
    local row = rows[r]
    local b = row_bar(r)
    local bar = bars[b] or {}
    local p = bar_pos(r)
    local sz = settings.icon_size
    for i = 1, C.SLOTS do
        local slot = bar[i]
        local label = slot and slot.label or ''
        local key = slot_key(r, b, i)
        local box, img, frame, nm = row.slots[i], row.icons[i], row.frames[i], row.names[i]
        local x, y = slot_x(r, i)
        if settings.icons then
            frame:size(sz, sz) frame:pos(x, y)
            img:path(icon_for(slot))
            img:size(sz, sz)
            img:pos(x, y)
            img:color(255, 255, 255)
            row.glows[i]:size(sz + 16, sz + 16)
            row.glows[i]:pos(x - 8, y - 8)
            nm:size(settings.name_size)
            nm:text(label:sub(1, 8))
            local w = math.floor(#label:sub(1, 8) * settings.name_size * 0.75)
            nm:pos(x + math.floor((sz - w) / 2), y + sz + 1)
            box:text(key)
            box:size(8)
            box:bg_alpha(0)
            box:pad(1)
            box:pos(x + 1, y)
        else
            box:text(string.format('%-3s\n%-8s', key, label:sub(1, 8)))
            box:size(10)
            box:bg_alpha(180)
            box:pad(6)
            box:pos(x, y)
        end
        if editor.open then box:color(140, 220, 255) else box:color(255, 255, 255) end
        slot_state[r .. ':' .. i] = nil
    end
    row.grip:text(string.format('%2d\n::', b))
    row.grip:pos(p.x - 26, p.y)
    if C.after_draw then C.after_draw(r) end
end

refresh = function()
    for r = 1, C.MAX_ROWS do draw_row(r) end
end

local function new_image(path)
    return images.new({
        pos = {x = 0, y = 0},
        size = {width = settings.icon_size, height = settings.icon_size},
        texture = {path = path, fit = false},
        draggable = false,
    })
end

local function create_boxes()
    for r = 1, C.MAX_ROWS do
        rows[r] = {grip = new_box('', 4), slots = {}, icons = {}, frames = {}, glows = {}, cds = {}, names = {}, counts = {}}
        rows[r].grip:color(180, 180, 180)
        for i = 1, C.SLOTS do
            rows[r].frames[i] = new_image(C.ICON_DIR .. 'empty.png')
            rows[r].icons[i]  = new_image(C.ICON_DIR .. 'empty.png')
            rows[r].glows[i]  = new_image(C.ICON_DIR .. 'glow.png')
            rows[r].slots[i]  = new_box('')
            local cd = new_box('', 0)
            cd:size(14)
            cd:bold(true)
            cd:bg_alpha(0)
            cd:stroke_width(2)
            cd:stroke_alpha(255)
            rows[r].cds[i] = cd
            local ct = new_box('', 0)
            ct:size(9)
            ct:bold(true)
            ct:bg_alpha(0)
            ct:stroke_width(2)
            ct:stroke_alpha(255)
            rows[r].counts[i] = ct
            local nm = new_box('', 1)
            nm:size(settings.name_size)
            nm:bg_alpha(170)
            nm:stroke_width(2)
            nm:stroke_alpha(255)
            rows[r].names[i] = nm
        end
    end
end

-- flash a slot when it is used
local function flash(b, i)
    for r = 1, shown_count() do
        if row_bar(r) == b then
            local box, img = rows[r].slots[i], rows[r].icons[i]
            box:color(255, 220, 90)
            img:color(255, 220, 90)
            coroutine.schedule(function()
                box:color(editor.open and 140 or 255, editor.open and 220 or 255, 255)
                slot_state[r .. ':' .. i] = nil   -- let the state update repaint it
            end, 0.2)
        end
    end
end

---------------------------------------------------------------- actions
-- Like FFXIV: a heal or buff that would open FFXI's party cursor goes on your
-- current target if it's in your party or alliance, otherwise on you.
local function resolve_cmd(cmd)
    if not settings.smart_heal then return cmd end
    if not (cmd:find('<stpt>', 1, true) or cmd:find('<stpc>', 1, true) or cmd:find('<stal>', 1, true)) then
        return cmd
    end
    local t = windower.ffxi.get_mob_by_target('t')
    local me = windower.ffxi.get_player()
    local to = '<me>'
    if t and me and t.id ~= me.id and (t.in_party or t.in_alliance) then to = '<t>' end
    return (cmd:gsub('<st%a%a>', to))
end

-- runs a slot's command. A macro is lines joined by " | ", with "/wait N" between:
--   /ja "Composure" <me> | /wait 1.5 | /ma "Refresh III" <stpt>
function C.run(cmd)
    local parts = {}
    for line in (cmd .. ' | '):gmatch('(.-)%s*|%s*') do
        line = line:gsub('^%s+', '')
        if line ~= '' then
            local w = line:match('^/wait%s+([%d%.]+)$')
            if w then parts[#parts + 1] = 'wait ' .. w
            elseif line:sub(1, 2) == '//' then parts[#parts + 1] = line:sub(3)
            else parts[#parts + 1] = 'input ' .. line end
        end
    end
    if #parts > 0 then windower.send_command(table.concat(parts, '; ')) end
end

local function use_slot(b, i)
    local slot = bars[b] and bars[b][i]
    if not slot or not slot.cmd then return end
    local cmd = resolve_cmd(slot.cmd)
    C.fade_wake = wall.t + 4   -- using a slot brings faded bars back for a moment
    flash(b, i)
    -- while you're casting, game actions wait in the queue (like FFXIV)
    if settings.queue and qstate.casting and cmd:sub(1, 1) == '/' and cmd:sub(1, 2) ~= '//' then
        qstate.cmd, qstate.b, qstate.i = cmd, b, i
        return
    end
    C.run(cmd)
end

local function page(r, dir)
    local b = row_base(r) + dir
    if b > C.MAX_BARS then b = 1 elseif b < 1 then b = C.MAX_BARS end
    settings['row' .. r] = b
    config.save(settings)
    refresh()
end

---------------------------------------------------------------- cooldowns, dimming, buff glow
C.STOPPED = {2, 19, 10, 7, 28, 14, 17}   -- sleep, stun, petrify, terror, charm
local function fmt_cd(s)
    if s >= 60 then return string.format('%dm', math.ceil(s / 60)) end
    return tostring(math.ceil(s))
end

-- Skillchains: SC[first][second] = result (from Ivaar's SkillChains addon chart)
C.SC = {
    Light        = {Light = 'Light'},
    Darkness     = {Darkness = 'Darkness'},
    Gravitation  = {Distortion = 'Darkness', Fragmentation = 'Fragmentation'},
    Fragmentation = {Fusion = 'Light', Distortion = 'Distortion'},
    Distortion   = {Gravitation = 'Darkness', Fusion = 'Fusion'},
    Fusion       = {Fragmentation = 'Light', Gravitation = 'Gravitation'},
    Compression  = {Transfixion = 'Transfixion', Detonation = 'Detonation'},
    Liquefaction = {Impaction = 'Fusion', Scission = 'Scission'},
    Induration   = {Reverberation = 'Fragmentation', Compression = 'Compression', Impaction = 'Impaction'},
    Reverberation = {Induration = 'Induration', Impaction = 'Impaction'},
    Transfixion  = {Scission = 'Distortion', Reverberation = 'Reverberation', Compression = 'Compression'},
    Scission     = {Liquefaction = 'Liquefaction', Reverberation = 'Reverberation', Detonation = 'Detonation'},
    Detonation   = {Compression = 'Gravitation', Scission = 'Scission'},
    Impaction    = {Liquefaction = 'Liquefaction', Detonation = 'Detonation'},
}
C.SC_OPEN, C.SC_CLOSE = 3, 10   -- seconds after a WS when the next one can chain

local function chains_with(props, sc)
    for _, a in ipairs(props or {}) do
        for _, b in ipairs(sc or {}) do
            if C.SC[a] and C.SC[a][b] then return true end
        end
    end
    return false
end

local item_tick = 0
local function count_items()
    item_counts = {}
    for _, bag in ipairs({'inventory', 'temporary'}) do
        local items = windower.ffxi.get_items(bag)
        if type(items) == 'table' then
            for _, it in pairs(items) do
                if type(it) == 'table' and it.id and it.id > 0 then
                    item_counts[it.id] = (item_counts[it.id] or 0) + (it.count or 1)
                end
            end
        end
    end
end

C.GLOW_PATH = {buff = 'glow.png', ready = 'glow.png', chain = 'glow_chain.png', queue = 'glow_queue.png'}

local function update_states()
    if not visible then return end
    local p = windower.ffxi.get_player()
    if not p then return end
    local buffs = {}
    for _, id in ipairs(p.buffs or {}) do buffs[id] = true end
    local srec = windower.ffxi.get_spell_recasts() or {}
    local arec = windower.ffxi.get_ability_recasts() or {}
    local t = windower.ffxi.get_mob_by_target('t')
    local tdist = t and t.distance and math.sqrt(t.distance) or nil
    local tsize = t and t.model_size or 0
    local mp, tp = p.vitals and p.vitals.mp or 0, p.vitals and p.vitals.tp or 0
    local stopped = false
    for _, id in ipairs(C.STOPPED) do if buffs[id] then stopped = true end end
    local silenced, amnesia = buffs[6] or buffs[29], buffs[16]
    item_tick = item_tick + 1
    if item_tick % 5 == 1 then count_items() end
    local res_t = t and resonance[t.id]
    local chain_open = res_t and (wall.t - res_t.at) >= C.SC_OPEN and (wall.t - res_t.at) <= C.SC_CLOSE

    for r = 1, shown_count() do
        local row = rows[r]
        local bar = bars[row_bar(r)] or {}
        for i = 1, C.SLOTS do
            local slot = bar[i]
            local info = slot and slot.cmd and slot_info(slot.cmd)
            local cd, bad, far, glow = 0, false, false, false
            local count = nil
            if info then
                if info.kind == 'spell' then
                    cd = (srec[info.recast_id] or 0) / 60
                    bad = silenced or stopped or info.mp > mp
                    far = info.enemy and tdist and tdist > 21 + tsize
                elseif info.kind == 'ja' or info.kind == 'pet' then
                    cd = info.recast_id and arec[info.recast_id] or 0
                    bad = amnesia or stopped or info.mp > mp or info.tp > tp
                    far = info.enemy and tdist and tdist > 18 + tsize
                elseif info.kind == 'ws' then
                    bad = amnesia or stopped or tp < 1000
                    far = tdist and tdist > 4 + tsize
                elseif info.kind == 'item' then
                    count = item_counts[info.id] or 0
                    bad = count == 0 or stopped
                end
                if not settings.cooldowns then cd = 0 end
                if not settings.dim then bad, far = false, false end
                -- glow: queued > skillchain partner > WS ready > missing buff
                if qstate.cmd and qstate.b == row_bar(r) and qstate.i == i then
                    glow = 'queue'
                elseif settings.ws_helper and info.kind == 'ws' and not bad and not far then
                    glow = (chain_open and chains_with(res_t.props, info.sc)) and 'chain' or 'ready'
                elseif settings.reminders and info.self_buff and not buffs[info.status] and cd <= 0 and not bad then
                    glow = 'buff'
                end
            end
            local key = r .. ':' .. i
            local state = string.format('%s|%s|%s|%s|%s', cd > 0 and fmt_cd(cd) or '', tostring(bad), tostring(far),
                                        tostring(glow), tostring(count))
            if slot_state[key] ~= state then
                slot_state[key] = state
                local img, box, cdb = row.icons[i], row.slots[i], row.cds[i]
                if settings.icons then
                    if cd > 0 then img:color(70, 70, 70)
                    elseif far then img:color(220, 90, 90)
                    elseif bad then img:color(110, 110, 110)
                    else img:color(255, 255, 255) end
                    if cd > 0 then
                        local txt = fmt_cd(cd)
                        cdb:text(txt)
                        local x, y = slot_x(r, i)
                        local sz = settings.icon_size
                        cdb:pos(x + math.floor((sz - #txt * 10) / 2), y + math.floor(sz / 2) - 11)
                        cdb:show()
                    else
                        cdb:hide()
                    end
                    if glow then
                        row.glows[i]:path(C.ICON_DIR .. C.GLOW_PATH[glow])
                        row.glows[i]:show()
                    else
                        row.glows[i]:hide()
                    end
                    local ctb = row.counts[i]
                    if count then
                        local txt = tostring(count)
                        local x, y = slot_x(r, i)
                        local sz = settings.icon_size
                        ctb:text(txt)
                        ctb:pos(x + sz - #txt * 7 - 2, y + sz - 15)
                        if count == 0 then ctb:color(255, 110, 110) else ctb:color(255, 255, 255) end
                        ctb:show()
                    else
                        ctb:hide()
                    end
                else
                    cdb:hide() row.glows[i]:hide() row.counts[i]:hide()
                    if cd > 0 or bad then box:color(130, 130, 130)
                    elseif far then box:color(230, 110, 110)
                    else box:color(editor.open and 140 or 255, editor.open and 220 or 255, 255) end
                end
            end
        end
    end
end

---------------------------------------------------------------- tooltip text
-- which jobs can use a spell / ability / weapon skill: "Jobs: WHM 1*, RDM 3, SCH 5"
-- (* = your main or support job). Abilities and WS come from data/jobsets.lua.
function C.jobsets()
    if C.js == nil then
        local fn = loadfile(C.DATA .. 'jobsets.lua')
        local ok, t = false, nil
        if fn then ok, t = pcall(fn) end
        C.js = (ok and type(t) == 'table') and t or false
    end
    return C.js or {ja = {}, ws = {}}
end

function C.jobs_line(kind, r)
    local p = windower.ffxi.get_player() or {}
    local mine = {[p.main_job or ''] = true, [p.sub_job or ''] = true}
    local list = {}
    if kind == 'spell' then
        for jid, lv in pairs(r.levels or {}) do
            local j = res.jobs[jid]
            if j and j.ens and lv and lv > 0 and lv < 1000 then list[#list + 1] = {j.ens, lv} end
        end
    elseif kind == 'ja' or kind == 'pet' then
        for _, e in ipairs(C.jobsets().ja[r.id] or {}) do
            if e[1] ~= 'MON' and e[1] ~= 'NONE' then list[#list + 1] = {e[1], e[2]} end
        end
    elseif kind == 'ws' then
        local w = C.jobsets().ws[r.id]
        if w then
            local L = {}
            for _, j in ipairs(w.jobs or {}) do L[#L + 1] = j .. (mine[j] and '*' or '') end
            if #L == 0 then return nil end
            local text = 'Jobs: ' .. table.concat(L, ' ')
            return text
        end
        return nil
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b) return a[2] < b[2] or (a[2] == b[2] and a[1] < b[1]) end)
    local L = {}
    for i, e in ipairs(list) do
        L[#L + 1] = e[1] .. ' ' .. e[2] .. (mine[e[1]] and '*' or '')
    end
    -- wrap long lists so the tooltip stays narrow
    local lines, cur = {}, 'Jobs: '
    for i, t in ipairs(L) do
        local add = (cur == 'Jobs: ' and '' or ', ') .. t
        if #cur + #add > 44 then lines[#lines + 1] = cur cur = '      ' .. t else cur = cur .. add end
    end
    lines[#lines + 1] = cur
    return table.concat(lines, '\n')
end

local function tooltip_text(slot)
    if not slot or not slot.cmd then return nil end
    if slot.cmd:find('|', 1, true) then
        local L = {'Macro: ' .. (slot.label or '')}
        for line in (slot.cmd .. '|'):gmatch('%s*(.-)%s*|') do
            if line ~= '' then L[#L + 1] = '  ' .. line end
        end
        L[#L + 1] = 'Edit the lines in the bars file, then //hy reload'
        return table.concat(L, '\n')
    end
    local info = slot_info(slot.cmd)
    local name = slot.cmd:match('"(.-)"') or slot.label
    if not info then return name end
    local r = info.res
    local L = {name}
    if info.kind == 'spell' then
        local skill = res.skills and res.skills[r.skill]
        L[#L + 1] = (skill and skill.en) or r.type or 'Magic'
        L[#L + 1] = string.format('MP %d   Cast %ss   Recast %ss', r.mp_cost or 0,
            tostring(r.cast_time or '?'), tostring(r.recast or '?'))
        local left = (windower.ffxi.get_spell_recasts() or {})[info.recast_id] or 0
        if left > 0 then L[#L + 1] = string.format('Ready in %ds', math.ceil(left / 60)) end
    elseif info.kind == 'ja' or info.kind == 'pet' then
        L[#L + 1] = info.kind == 'pet' and 'Pet command' or 'Job ability'
        local cost = {}
        if (r.mp_cost or 0) > 0 then cost[#cost + 1] = 'MP ' .. r.mp_cost end
        if (r.tp_cost or 0) > 0 then cost[#cost + 1] = 'TP ' .. r.tp_cost end
        if #cost > 0 then L[#L + 1] = table.concat(cost, '   ') end
        local left = info.recast_id and (windower.ffxi.get_ability_recasts() or {})[info.recast_id] or 0
        if left > 0 then L[#L + 1] = string.format('Ready in %ds', math.ceil(left)) end
    elseif info.kind == 'ws' then
        L[#L + 1] = 'Weapon skill   TP 1000+'
    end
    local jl = C.jobs_line(info.kind, r)
    if jl and r.type ~= 'Trust' then L[#L + 1] = jl end
    local tgs = {}
    for k in pairs(r.targets or {}) do tgs[#tgs + 1] = k end
    if #tgs > 0 then table.sort(tgs) L[#L + 1] = 'Target: ' .. table.concat(tgs, ', ') end
    if info.self_buff then L[#L + 1] = 'Glows when this buff is missing' end
    if r.type == 'Trust' then
        local t = trust_info(name)
        if t then
            L[#L + 1] = 'Trust: ' .. t[1] .. ((t[2] ~= '') and (', ' .. t[2] .. ((t[3] ~= '') and ('/' .. t[3]) or '')) or '')
        end
    end
    return table.concat(L, '\n')
end

---------------------------------------------------------------- tab targeting
local function angle_off(a, b)
    local d = (a - b) % (2 * math.pi)
    if d > math.pi then d = d - 2 * math.pi end
    return math.abs(d)
end

-- true for trusts, pets and anyone in your party or alliance
local function is_friendly(m)
    if m.in_party or m.in_alliance or m.charmed then return true end
    if m.spawn_type == 14 then return true end   -- trusts
    local party = windower.ffxi.get_party() or {}
    for _, k in ipairs({'p0','p1','p2','p3','p4','p5','a10','a11','a12','a13','a14','a15','a20','a21','a22','a23','a24','a25'}) do
        local pm = party[k]
        if pm and pm.mob then
            if pm.mob.id == m.id then return true end
            if pm.mob.pet_index and pm.mob.pet_index == m.index then return true end
        end
    end
    return false
end

local function nearby_enemies()
    local me = windower.ffxi.get_mob_by_target('me')
    if not me then return {} end
    local cone = math.rad(tonumber(settings.front_angle) or 60)
    local front_first = settings.tab_mode ~= 'nearest'
    local list = {}
    for _, m in pairs(windower.ffxi.get_mob_array()) do
        -- spawn_type 16 = monster; distance is squared
        if m.valid_target and m.spawn_type == 16 and m.hpp > 0 and m.id ~= me.id and not is_friendly(m) then
            local d = math.sqrt(m.distance)
            if d <= settings.range then
                local dir = -math.atan2(m.y - me.y, m.x - me.x)
                local front = angle_off(dir, me.facing or 0) <= cone
                list[#list + 1] = {mob = m, dist = d, front = front}
            end
        end
    end
    -- Windower can't read the camera, so "in view" means in front of where your
    -- character faces (FFXI's camera normally looks the same way).
    if front_first then
        local ahead = {}
        for _, e in ipairs(list) do if e.front then ahead[#ahead + 1] = e end end
        if #ahead > 0 then list = ahead end   -- nothing ahead: fall back to anywhere
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    return list
end

local tab_target_id = nil   -- the last mob Tab picked

local function set_target(mob)
    -- Fakes an "assist response" so the client targets the mob.
    local player = windower.ffxi.get_player()
    if not player then return end
    tab_target_id = mob.id
    if settings.tab_unlock then
        -- the fake assist can lock you on; turn the lock off so Escape works normally
        -- check a few times quickly so the camera barely swings
        for _, delay in ipairs({0.05, 0.15, 0.35}) do
            coroutine.schedule(function()
                local p = windower.ffxi.get_player()
                if p and p.target_locked then windower.send_command('input /lockon') end
            end, delay)
        end
    end
    packets.inject(packets.new('incoming', 0x058, {
        ['Player']       = player.id,
        ['Target']       = mob.id,
        ['Player Index'] = player.index,
    }))
end

-- Drop your target: release lock-on if it's on, then press Escape.
local function clear_target()
    tab_target_id = nil
    local p = windower.ffxi.get_player()
    if p and p.target_locked then
        windower.send_command('input /lockon; wait 0.3; setkey escape down; wait 0.05; setkey escape up')
    else
        windower.send_command('setkey escape down; wait 0.05; setkey escape up')
    end
end

-- Keep the same order while you keep pressing Tab (like FFXIV), so turning
-- toward a new target doesn't reshuffle the list. A fresh list is made after 3s.
local cycle = {ids = {}, at = 0, clock = 0}

local function cycle_target(dir)
    local now = cycle.clock
    local fresh = (now - cycle.at) > 3 or #cycle.ids == 0
    cycle.at = now
    if fresh then
        cycle.ids = {}
        for _, e in ipairs(nearby_enemies()) do cycle.ids[#cycle.ids + 1] = e.mob.id end
    end
    -- drop anything that died, left or went out of range
    local live = {}
    for _, id in ipairs(cycle.ids) do
        local m = windower.ffxi.get_mob_by_id(id)
        if m and m.valid_target and m.hpp > 0 and math.sqrt(m.distance) <= settings.range then
            live[#live + 1] = m
        end
    end
    if #live == 0 and not fresh then
        cycle.ids = {}
        return cycle_target(dir)
    end
    if #live == 0 then return end
    local cur = windower.ffxi.get_mob_by_target('t')
    local pos = 0
    if cur then
        for i, m in ipairs(live) do
            if m.id == cur.id then pos = i break end
        end
    end
    local nxt = pos + dir
    if nxt < 1 then nxt = #live elseif nxt > #live then nxt = 1 end
    set_target(live[nxt])
end

---------------------------------------------------------------- action list
C.ROMAN = {[' VI$'] = '6', [' V$'] = '5', [' IV$'] = '4', [' III$'] = '3', [' II$'] = '2'}

-- Make a button label of 8 characters or less from a name.
local function make_label(name)
    local s = name
    if #s <= 8 then return s end
    for pat, n in pairs(C.ROMAN) do
        if s:find(pat) then s = s:gsub(pat, n) break end
    end
    if #s <= 8 then return s end
    s = s:gsub("'", ''):gsub('%-', '')
    if #s <= 8 then return s end
    local nospace = s:gsub(' ', '')
    if #nospace <= 8 then return nospace end
    -- drop vowels after the first letter of each word
    local words = {}
    for w in s:gmatch('%S+') do
        words[#words + 1] = w:sub(1, 1) .. w:sub(2):gsub('[aeiouAEIOU]', '')
    end
    s = table.concat(words, '')
    return s:sub(1, 8)
end

local function pick_target(targets)
    if not targets then return '<t>' end
    if targets.Enemy then return '<t>' end
    if targets.Party or targets.Ally or targets.Player or targets.NPC then return '<stpt>' end
    return '<me>'
end

local function ids_of(t)
    local out = {}
    if not t then return out end
    for k, v in pairs(t) do
        local id = type(v) == 'number' and v or (type(k) == 'number' and v and k) or nil
        if id then out[#out + 1] = id end
    end
    return out
end

C.SPELL_KIND = {
    WhiteMagic = 'Magic', BlackMagic = 'Magic', BlueMagic = 'Magic', BardSong = 'Magic',
    Ninjutsu = 'Magic', SummonerPact = 'Magic', Geomancy = 'Magic', Trust = 'Trust',
}

---------------------------------------------------------------- extras: job gauge, SP ready, cooldown list, damage numbers
-- Everything lives in G so it adds only one top-level name (Lua allows 200).
local G = {gauge = {}, cd = {}, fly = {pool = {}, next = 1}, roll = nil, screen = {w = 1920, h = 1080}, moving = false, marks = {}}

-- each job's SP (1-hour) ability, shown on the gauge as "SP ready"
G.SP1 = {WAR = 'Mighty Strikes', MNK = 'Hundred Fists', WHM = 'Benediction', BLM = 'Manafont',
         RDM = 'Chainspell', THF = 'Perfect Dodge', PLD = 'Invincible', DRK = 'Blood Weapon',
         BST = 'Familiar', BRD = 'Soul Voice', RNG = 'Eagle Eye Shot', SAM = 'Meikyo Shisui',
         NIN = 'Mijin Gakure', DRG = 'Spirit Surge', SMN = 'Astral Flow', BLU = 'Azure Lore',
         COR = 'Wild Card', PUP = 'Overdrive', DNC = 'Trance', SCH = 'Tabula Rasa',
         GEO = 'Bolster', RUN = 'Elemental Sforzo'}

function G.panel_box(pad)
    local b = new_box('', pad or 4)
    b:bg_color(C.col('bg')) b:bg_alpha(215)
    b:stroke_width(1) b:stroke_alpha(200)
    return b
end

function G.create()
    G.gauge.title = G.panel_box(3)
    G.gauge.title:bold(true)
    G.gauge.body = G.panel_box(4)
    G.cd.title = G.panel_box(3)
    G.cd.title:bold(true)
    G.cd.title:text('Cooldowns')
    G.cd.body = G.panel_box(4)
    for i = 1, 14 do
        local b = new_box('', 0)
        b:bg_alpha(0) b:bold(true) b:stroke_width(2) b:stroke_alpha(255)
        b:size(14)
        G.fly.pool[i] = {box = b, life = 0}
    end
    local ws = windower.get_windower_settings and windower.get_windower_settings()
    if ws then G.screen.w, G.screen.h = ws.ui_x_res or ws.x_res or 1920, ws.ui_y_res or ws.y_res or 1080 end
end

function G.hide_all()
    G.gauge.title:hide() G.gauge.body:hide()
    G.cd.title:hide() G.cd.body:hide()
    for _, f in ipairs(G.fly.pool) do f.box:hide() f.life = 0 end
end

---------------------------------------------------------------- job gauge
function G.pips(n, max)
    n = math.max(0, math.min(n, max))
    return string.rep('o', n) .. string.rep('.', max - n)
end

-- names of the buffs you have right now, counted
function G.buff_names(p)
    local names = {}
    for _, id in ipairs(p.buffs or {}) do
        local b = res.buffs[id]
        if b then names[b.en] = (names[b.en] or 0) + 1 end
    end
    return names
end

function G.gauge_lines(p, names)
    local job = p.main_job
    local L = {}
    if job == 'DNC' then
        local fm = 0
        for k = 1, 5 do if names['Finishing Move ' .. k] then fm = k end end
        if names['Finishing Move (6+)'] then fm = 6 end
        L[#L + 1] = 'Finishing Moves  ' .. G.pips(fm, 6)
    elseif job == 'COR' then
        if names['Bust'] then
            L[#L + 1] = 'BUST'
        elseif G.roll then
            L[#L + 1] = G.roll.name .. ': ' .. G.roll.value
        end
        if names['Double-Up Chance'] then L[#L + 1] = 'Double-Up ready' end
    elseif job == 'SCH' then
        local rc = (windower.ffxi.get_ability_recasts() or {})[231] or 0
        L[#L + 1] = rc > 0 and string.format('Stratagems  recharging %ds', math.ceil(rc)) or 'Stratagems  full'
    elseif job == 'RUN' then
        local runes = {}
        for _, r in ipairs({'Ignis', 'Gelus', 'Flabra', 'Tellus', 'Sulpor', 'Unda', 'Lux', 'Tenebrae'}) do
            if names[r] then runes[#runes + 1] = r .. (names[r] > 1 and (' x' .. names[r]) or '') end
        end
        L[#L + 1] = 'Runes  ' .. (#runes > 0 and table.concat(runes, ', ') or '-')
    elseif job == 'NIN' then
        local sh = names['Copy Image (4+)'] and 4 or names['Copy Image (3)'] and 3 or
                   names['Copy Image (2)'] and 2 or names['Copy Image'] and 1 or 0
        L[#L + 1] = 'Shadows  ' .. G.pips(sh, 4)
    elseif job == 'WHM' then
        L[#L + 1] = 'Afflatus  ' .. (names['Afflatus Solace'] and 'Solace' or names['Afflatus Misery'] and 'Misery' or '-')
    elseif job == 'RDM' then
        L[#L + 1] = 'Composure  ' .. (names['Composure'] and 'on' or 'OFF')
    elseif job == 'THF' then
        L[#L + 1] = 'Sneak Attack ' .. (names['Sneak Attack'] and 'on' or '-') ..
                    '   Trick Attack ' .. (names['Trick Attack'] and 'on' or '-')
    elseif job == 'WAR' then
        local on = {}
        for _, b in ipairs({'Berserk', 'Aggressor', 'Warcry', 'Defender'}) do if names[b] then on[#on + 1] = b end end
        L[#L + 1] = 'Buffs  ' .. (#on > 0 and table.concat(on, ', ') or '-')
    end
    if job == 'BST' or job == 'SMN' or job == 'PUP' or job == 'DRG' then
        local pet = windower.ffxi.get_mob_by_target('pet')
        L[#L + 1] = pet and string.format('%s  HP %d%%', pet.name or 'Pet', pet.hpp or 0) or 'No pet'
    end
    return L
end

function G.update_gauge()
    local g = G.gauge
    if not visible or not settings.job_gauge then g.title:hide() g.body:hide() return end
    local p = windower.ffxi.get_player()
    if not p then return end
    local L = G.gauge_lines(p, G.buff_names(p))
    -- SP ability (like FFXIV's Limit Break)
    local sp = (windower.ffxi.get_ability_recasts() or {})[0]
    local sp_name = G.SP1[p.main_job]
    if sp_name and sp then
        if sp <= 0 then
            L[#L + 1] = 'SP READY  ' .. sp_name
        else
            L[#L + 1] = string.format('SP %d:%02d  %s', math.floor(sp / 3600), math.floor(sp % 3600 / 60), sp_name)
        end
    end
    if #L == 0 and G.moving then L[1] = '(no gauge for this job)' end
    if #L == 0 then g.title:hide() g.body:hide() return end
    local x, y = settings.gauge.x, settings.gauge.y
    g.title:text((p.main_job or '') .. ' gauge')
    g.title:pos(x, y)
    g.body:text(table.concat(L, '\n'))
    g.body:pos(x, y + 22)
    local ready = sp and sp <= 0
    if ready then g.body:color(255, 235, 150) else g.body:color(235, 238, 248) end
    g.title:show() g.body:show()
end

---------------------------------------------------------------- cooldown list
function G.update_cd()
    local c = G.cd
    if not visible or not settings.cd_list then c.title:hide() c.body:hide() return end
    local list = {}
    local ar = windower.ffxi.get_ability_recasts() or {}
    for id, secs in pairs(ar) do
        if secs and secs > 0 and id ~= 0 then
            local r = res.ability_recasts and res.ability_recasts[id]
            list[#list + 1] = {name = r and r.en or ('Ability ' .. id), left = secs}
        end
    end
    local sr = windower.ffxi.get_spell_recasts() or {}
    for id, ticks in pairs(sr) do
        if ticks and ticks > 0 then
            local r = res.spells[id]
            if r and r.type ~= 'Trust' then list[#list + 1] = {name = r.en, left = ticks / 60} end
        end
    end
    if #list == 0 and G.moving then list[1] = {name = 'Sample ability', left = 42} end
    if #list == 0 then c.title:hide() c.body:hide() return end
    table.sort(list, function(a, b) return a.left < b.left end)
    local L = {}
    for i = 1, math.min(10, #list) do
        local e = list[i]
        local t = e.left >= 60 and string.format('%d:%02d', math.floor(e.left / 60), math.floor(e.left % 60))
                                or string.format('%ds', math.ceil(e.left))
        L[#L + 1] = string.format('%-18s %6s', e.name:sub(1, 18), t)
    end
    local x, y = settings.cdlist.x, settings.cdlist.y
    c.title:pos(x, y)
    c.body:text(table.concat(L, '\n'))
    c.body:pos(x, y + 22)
    c.title:show() c.body:show()
end

---------------------------------------------------------------- damage numbers (flytext)
-- dealt: right of center, taken: left of center, heals: green
G.DMG = {[1] = 'hit', [67] = 'crit', [2] = 'spell', [252] = 'spell', [185] = 'ws', [187] = 'ws',
                 [110] = 'ja', [352] = 'hit', [353] = 'crit', [264] = 'spell', [157] = 'ws'}
G.HEAL = {[7] = true, [24] = true, [102] = true, [263] = true, [367] = true}

function G.fly_add(text, kind)
    if not settings.flytext then return end
    local f = G.fly.pool[G.fly.next]
    G.fly.next = G.fly.next % #G.fly.pool + 1
    local cx, cy = G.screen.w / 2, G.screen.h / 2
    local jitter = (G.fly.next % 5) * 14 - 28
    if kind == 'taken' then f.x, f.y = cx - 220 + jitter, cy - 40
    elseif kind == 'heal' then f.x, f.y = cx - 40 + jitter, cy - 80
    else f.x, f.y = cx + 140 + jitter, cy - 60 end
    f.box:text(text)
    f.box:size(kind == 'crit' and 18 or 14)
    if kind == 'taken' then f.box:color(255, 110, 110)
    elseif kind == 'heal' then f.box:color(130, 240, 140)
    elseif kind == 'crit' then f.box:color(255, 220, 90)
    else f.box:color(255, 255, 255) end
    f.box:alpha(255)
    f.box:pos(f.x, f.y)
    f.box:show()
    f.life = 1.3
end

function G.fly_step(dt)
    for _, f in ipairs(G.fly.pool) do
        if f.life > 0 then
            f.life = f.life - dt
            f.y = f.y - 40 * dt
            f.box:pos(f.x, f.y)
            if f.life < 0.5 then f.box:alpha(math.max(0, math.floor(255 * f.life / 0.5))) end
            if f.life <= 0 then f.box:hide() end
        end
    end
end

-- called from the action event
function G.track(act)
    local me = windower.ffxi.get_player()
    if not me then return end
    -- COR roll total (Phantom Roll and Double-Up)
    if act.actor_id == me.id and act.category == 6 then
        local ja = res.job_abilities[act.param]
        local a = act.targets and act.targets[1] and act.targets[1].actions and act.targets[1].actions[1]
        if ja and a then
            if ja.type == 'CorsairRoll' then G.roll = {name = ja.en, value = a.param}
            elseif ja.en == 'Double-Up' and G.roll then G.roll.value = a.param end
        end
    end
    if not settings.flytext or not visible then return end
    for _, t in ipairs(act.targets or {}) do
        for _, a in ipairs(t.actions or {}) do
            local dmg = G.DMG[a.message]
            if G.HEAL[a.message] and t.id == me.id and (a.param or 0) > 0 then
                G.fly_add('+' .. a.param, 'heal')
            elseif dmg and (a.param or 0) > 0 then
                if act.actor_id == me.id and t.id ~= me.id then
                    G.fly_add(tostring(a.param), dmg == 'crit' and 'crit' or 'dealt')
                elseif t.id == me.id and act.actor_id ~= me.id then
                    G.fly_add('-' .. a.param, 'taken')
                end
            end
        end
    end
end

---------------------------------------------------------------- gear sets for the editor
-- FFXI's own /equipset and /lockstyleset, plus the sets in your GearSwap file
function G.gear_list()
    local out = {}
    for n = 1, 10 do
        out[#out + 1] = {name = 'Equip set ' .. n, label = 'Equip ' .. n, cmd = '/equipset ' .. n}
    end
    for n = 1, 10 do
        out[#out + 1] = {name = 'Lockstyle set ' .. n, label = 'Style ' .. n, cmd = '/lockstyleset ' .. n}
    end
    out[#out + 1] = {name = 'Lockstyle off', label = 'StyleOff', cmd = '/lockstyle off'}
    local p = windower.ffxi.get_player()
    if not p then return out end
    local dir = windower.windower_path .. 'addons/GearSwap/data/'
    local n, j = p.name or '', p.main_job or ''
    for _, f in ipairs({n .. '_' .. j .. '.lua', n .. '/' .. j .. '.lua', n .. '_' .. j .. '_Gear.lua',
                        n .. '/' .. n .. '_' .. j .. '.lua', j .. '.lua'}) do
        local fh = io.open(dir .. f, 'r')
        if fh then
            local seen = {}
            for line in fh:lines() do
                local path = line:match('^%s*sets%.([%w_%.]+)%s*=')
                if path and not seen[path] and #out < 140 then
                    seen[path] = true
                    local last = path:match('([%w_]+)$') or path
                    out[#out + 1] = {name = 'GS ' .. path, label = make_label(last),
                                     cmd = '//gs equip sets.' .. path}
                end
            end
            fh:close()
            break
        end
    end
    return out
end

local function build_list()
    local list = {}
    local p = windower.ffxi.get_player()
    if not p then editor.list = list return end
    local mj, ml = p.main_job_id, p.main_job_level or 0
    local sj, sl = p.sub_job_id, p.sub_job_level or 0

    -- spells you know and can cast at your levels
    local known = windower.ffxi.get_spells() or {}
    for id, has in pairs(known) do
        local sp = res.spells[id]
        if has and sp and sp.levels then
            local lv = nil
            if mj and sp.levels[mj] and sp.levels[mj] <= ml then lv = sp.levels[mj] end
            if sj and sp.levels[sj] and sp.levels[sj] <= sl then
                if not lv or sp.levels[sj] < lv then lv = sp.levels[sj] end
            end
            local kind = C.SPELL_KIND[sp.type] or 'Magic'
            if lv or kind == 'Trust' then
                list[#list + 1] = {
                    name = sp.en, kind = kind, level = lv or 0,
                    cmd = (sp.prefix or '/magic') .. ' "' .. sp.en .. '" ' ..
                          (kind == 'Trust' and '<me>' or pick_target(sp.targets)),
                }
            end
        end
    end

    -- job abilities, blood pacts, weapon skills you can use now
    local ab = windower.ffxi.get_abilities() or {}
    for _, id in ipairs(ids_of(ab.job_abilities)) do
        local a = res.job_abilities[id]
        if a then
            local kind = (a.prefix == '/pet') and 'Pet' or 'Ability'
            list[#list + 1] = {
                name = a.en, kind = kind, level = 0,
                cmd = (a.prefix or '/jobability') .. ' "' .. a.en .. '" ' .. pick_target(a.targets),
            }
        end
    end
    for _, id in ipairs(ids_of(ab.weapon_skills)) do
        local w = res.weapon_skills[id]
        if w then
            list[#list + 1] = {name = w.en, kind = 'WS', level = 0,
                               cmd = '/weaponskill "' .. w.en .. '" <t>'}
        end
    end

    -- usable items you're carrying (inventory and temporary items)
    local seen_items = {}
    for _, bag in ipairs({'inventory', 'temporary'}) do
        local items = windower.ffxi.get_items(bag)
        if type(items) == 'table' then
            for _, it in pairs(items) do
                if type(it) == 'table' and it.id and it.id > 0 and not seen_items[it.id] then
                    seen_items[it.id] = true
                    local r = res.items[it.id]
                    if r and r.category == 'Usable' then
                        list[#list + 1] = {name = r.en, kind = 'Item', level = 0,
                                           cmd = '/item "' .. r.en .. '" ' .. pick_target(r.targets)}
                    end
                end
            end
        end
    end

    -- basics
    for _, e in ipairs({
        {name = 'Attack',     cmd = '/attack <t>'},
        {name = 'Attack off', cmd = '/attack off'},
        {name = 'Check',      cmd = '/check <t>'},
        {name = 'Heal',       cmd = '/heal'},
        {name = 'Assist',     cmd = '/assist <t>'},
        {name = 'Ranged',     cmd = '/shoot <t>'},
        {name = 'Lock on',    cmd = '/lockon <t>'},
        {name = 'Mount Roulette', cmd = '//hy mount random'},
        {name = 'Dismount',   cmd = '/dismount'},
    }) do
        list[#list + 1] = {name = e.name, kind = 'Basic', level = 0, cmd = e.cmd}
    end
    -- Hydaelyn windows (same as the menu bar)
    for _, m in ipairs(C.MENU) do
        list[#list + 1] = {name = 'Open ' .. m.name, label = m.short, kind = 'Basic', level = 0, cmd = m.cmd}
    end

    -- gear: FFXI equip/lockstyle sets and your GearSwap sets
    for _, e in ipairs(G.gear_list()) do
        list[#list + 1] = {name = e.name, label = e.label, kind = 'Gear', level = 0, cmd = e.cmd}
    end

    local order = {Basic = 1, Ability = 2, Pet = 3, WS = 4, Magic = 5, Trust = 6, Item = 7, Gear = 8}
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then return order[a.kind] < order[b.kind] end
        if a.kind == 'Trust' then
            -- trusts: grouped by role (tanks, melee, ranged, casters, healers, support)
            local ra, rb = trust_info(a.name), trust_info(b.name)
            local oa = ra and C.TRUST_ROLE_ORDER[ra[1]] or 9
            local ob = rb and C.TRUST_ROLE_ORDER[rb[1]] or 9
            if oa ~= ob then return oa < ob end
            return a.name < b.name
        end
        if a.level ~= b.level then return a.level < b.level end
        return a.name < b.name
    end)
    for _, e in ipairs(list) do e.label = e.label or make_label(e.name) end
    editor.list = list
end

C.CATS = {'All', 'Magic', 'Ability', 'Pet', 'WS', 'Trust', 'Item', 'Gear', 'Basic'}

local function shown_list()
    local out = {}
    local f = editor.filter and editor.filter:lower()
    for i, e in ipairs(editor.list) do
        if (editor.cat == 'All' or e.kind == editor.cat) and
           (not f or e.name:lower():find(f, 1, true)) then
            out[#out + 1] = i
        end
    end
    return out
end

---------------------------------------------------------------- editor drawing
C.ROWS = 16
C.ROW_W = 30
local ed = {cats = {}, rows = {}, icons = {}, done = nil, up = nil, down = nil, info = nil, close = nil, panel = nil,
            title = nil, barlabel = nil, prev = nil, next = nil, barval = nil, search = nil}

-- FFXI menu look: text sits on the blue window, buttons are lighter blue
local function ffxi_text(b)
    b:bg_alpha(0)
    b:stroke_width(1)
    b:stroke_alpha(200)
    return b
end
local function ffxi_button(b)
    b:bg_color(C.col('button'))
    b:bg_alpha(220)
    b:stroke_width(1)
    b:stroke_alpha(200)
    return b
end
-- tabs look like buttons; the open one is brighter with yellow text
local function ffxi_tab(b, active)
    if active then
        b:bg_color(C.col('tab_on')) b:bg_alpha(240) b:color(C.col('tab_on_text'))
    else
        b:bg_color(C.col('tab_off')) b:bg_alpha(210) b:color(C.col('tab_off_text'))
    end
end
-- the window's title doubles as its drag handle (full width, so it's easy to grab)
local function ffxi_title(text)
    local b = ffxi_text(new_box(string.format('%-48s', text), 5))
    b:bold(true)
    b:color(255, 255, 255)
    return b
end

local function create_editor()
    ed.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                           texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    ed.title = ffxi_title('Hydaelyn Editor')
    for i, c in ipairs(C.CATS) do ed.cats[i] = ffxi_button(new_box(c, 4)) end
    ed.barlabel = ffxi_text(new_box('Editing bar:', 3))
    ed.prev   = ffxi_button(new_box(' < ', 3))
    ed.barval = ffxi_text(new_box('1', 3))
    ed.barval:bold(true)
    ed.next   = ffxi_button(new_box(' > ', 3))
    ed.done = ffxi_button(new_box(' Done ', 4))
    ed.macro = ffxi_button(new_box(' Macro: Off ', 3))
    ed.search = ffxi_text(new_box('', 3))
    ed.search:bg_color(C.col('search')) ed.search:bg_alpha(235)
    for i = 1, C.ROWS do
        -- small icon beside each action in the list (same icon the bar will use)
        ed.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 18, height = 18},
                                  texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        ed.rows[i] = ffxi_text(new_box('', 3))
    end
    ed.up   = ffxi_button(new_box(' Up ', 4))
    ed.down = ffxi_button(new_box(' Down ', 4))
    ed.info = ffxi_text(new_box('', 4))
    ed.close = ffxi_button(new_box(' X ', 4))
    ed.close:bold(true)
end

local function editor_show(on)
    local all = {ed.panel, ed.title, ed.barlabel, ed.prev, ed.barval, ed.next, ed.done, ed.macro, ed.up, ed.down, ed.info, ed.close, ed.search}
    for _, b in ipairs(ed.cats) do all[#all + 1] = b end
    for _, b in ipairs(ed.rows) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
    if not on then for _, b in ipairs(ed.icons) do b:hide() end end
end

local function draw_editor()
    if not editor.open then return end
    local x, y = settings.editor.x, settings.editor.y
    ed.panel:pos(x - 10, y - 10)

    ed.title:pos(x - 4, y - 6)
    ed.close:pos(x + 352, y - 5)

    -- category tabs
    local cx = x
    for i, c in ipairs(C.CATS) do
        ed.cats[i]:text(c)
        ed.cats[i]:pos(cx, y + 30)
        ffxi_tab(ed.cats[i], c == editor.cat)
        cx = cx + (#c * 7) + 10
    end

    -- which bar you're editing (it shows in row 1 while the editor is open)
    ed.barlabel:pos(x, y + 60)
    ed.prev:pos(x + 96, y + 58)
    ed.barval:text(C.bar_name(row_base(1)))
    ed.barval:pos(x + 126, y + 60)
    ed.next:pos(x + 146, y + 58)
    ed.macro:text(editor.macro and ' Macro: On ' or ' Macro: Off ')
    if editor.macro then ed.macro:color(255, 220, 90) else ed.macro:color(255, 255, 255) end

    -- search box
    local stext = editor.filter or ''
    if typing == 'editor' then
        ed.search:text(string.format('%-24s', 'Find: ' .. stext .. '_'))
        ed.search:color(255, 255, 255)
    elseif stext ~= '' then
        ed.search:text(string.format('%-24s', 'Find: ' .. stext))
        ed.search:color(255, 235, 150)
    else
        ed.search:text(string.format('%-24s', 'Search...'))
        ed.search:color(140, 150, 185)
    end
    ed.search:pos(x + 192, y + 59)

    -- list rows
    local idx = shown_list()
    local max_scroll = math.max(0, #idx - C.ROWS)
    if editor.scroll > max_scroll then editor.scroll = max_scroll end
    if editor.scroll < 0 then editor.scroll = 0 end
    for r = 1, C.ROWS do
        local li = idx[editor.scroll + r]
        local e = li and editor.list[li]
        local line = ''
        if e then
            if e.kind == 'Trust' then
                line = string.format('%-20s %9s', e.name:sub(1, 20), trust_tag(e.name))
            else
                local tag = e.kind == 'Magic' and ('Lv' .. e.level) or e.kind
                line = string.format('%-21s %7s', e.name:sub(1, 21), tag)
            end
        end
        ed.rows[r]:text(string.format('%-' .. C.ROW_W .. 's', line))
        ed.rows[r]:pos(x + 22, y + 90 + (r - 1) * 20)
        if e then
            ed.icons[r]:path(icon_for({cmd = e.cmd}))
            ed.icons[r]:pos(x, y + 90 + (r - 1) * 20 + 1)
            ed.icons[r]:show()
        else
            ed.icons[r]:hide()
        end
        if li and li == editor.selected then
            ed.rows[r]:color(255, 255, 255)
            ed.rows[r]:bg_color(C.col('hl'))
            ed.rows[r]:bg_alpha(190)
        else
            ed.rows[r]:color(235, 238, 248)
            ed.rows[r]:bg_alpha(0)
        end
    end

    local by = y + 90 + C.ROWS * 20 + 8
    ed.up:pos(x, by)
    ed.down:pos(x + 50, by)
    ed.macro:pos(x + 130, by)
    ed.done:pos(x + 318, by)
    local first = #idx == 0 and 0 or editor.scroll + 1
    local last = math.min(#idx, editor.scroll + C.ROWS)
    local sel = editor.selected and editor.list[editor.selected]
    ed.info:text(string.format('%d-%d of %d', first, last, #idx) ..
        (editor.filter and ('  find: ' .. editor.filter) or '') ..
        '\n' .. (editor.cat == 'Trust' and 'Click a trust to call it, or drag it to a slot.' or
                  (sel and ('Picked: ' .. sel.name:sub(1, 24)) or 'Drag an action to a slot.')) ..
        '\n' .. (editor.macro and 'Macro on: drops add to a filled slot.' or 'Drag slots to swap. Right-click clears.'))
    ed.info:pos(x, by + 26)
end

local function open_editor(on)
    editor.open = on
    if on then
        update_job_from_player()
        build_list()
        editor.scroll, editor.selected = 0, nil
        editor_show(true)
        draw_editor()
        LAYER.raise('editor')
        msg('Editor open. Click an action, then a slot. //hy edit to close.')
    else
        editor_show(false)
        if typing == 'editor' then typing = nil end
        msg('Editor closed.')
    end
    refresh()
end

-- put an action from the list into a slot
local function assign(bar_n, slot_n, e)
    ensure_bar(bar_n)
    local old = bars[bar_n][slot_n]
    if e and editor.macro and editor.open and old and old.cmd then
        -- macro mode: add this action after what the slot already does
        old.cmd = old.cmd .. ' | /wait ' .. tostring(settings.macro_wait) .. ' | ' .. e.cmd
        if old.label and old.label:sub(-1) ~= '+' then old.label = old.label:sub(1, 7) .. '+' end
        msg('Macro now: ' .. old.cmd)
        save_bars()
        refresh()
        return
    end
    bars[bar_n][slot_n] = e and {label = e.label, cmd = e.cmd} or {}
    save_bars()
    refresh()
end

local function find_action(name)
    if #editor.list == 0 then build_list() end
    local n = name:lower()
    for _, e in ipairs(editor.list) do
        if e.name:lower() == n then return e end
    end
    for _, e in ipairs(editor.list) do
        if e.name:lower():find(n, 1, true) then return e end
    end
end

---------------------------------------------------------------- cast bar
local cast = {bg = nil, fill = nil, label = nil, active = false, name = '', elapsed = 0, dur = 1, done_at = nil}

local function create_castbar()
    cast.bg = images.new({pos = {x = 0, y = 0}, size = {width = settings.cast_w, height = 10},
                          texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    cast.bg:color(15, 15, 22) cast.bg:alpha(200)
    cast.fill = images.new({pos = {x = 0, y = 0}, size = {width = 1, height = 6},
                            texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    cast.fill:color(110, 190, 255)
    cast.label = new_box('', 2)
    cast.label:bg_alpha(0)
    cast.label:stroke_width(2)
    cast.label:stroke_alpha(255)
    cast.label:size(10)
end

local function cast_place()
    local x, y = settings.cast.x, settings.cast.y
    cast.label:pos(x, y)
    cast.bg:pos(x, y + 18)
    cast.bg:size(settings.cast_w, 10)
    cast.fill:pos(x + 2, y + 20)
end

local function cast_show(on)
    for _, o in ipairs({cast.bg, cast.fill, cast.label}) do
        if on then o:show() else o:hide() end
    end
end

local function cast_draw()
    local w = settings.cast_w - 4
    local pct = cast.dur > 0 and math.min(cast.elapsed / cast.dur, 1) or 1
    cast.fill:size(math.max(1, math.floor(w * pct)), 6)
    cast.label:text(string.format('%s   %.1f', cast.name, math.max(0, cast.dur - cast.elapsed)))
end

local function cast_start(name, seconds)
    qstate.casting = true
    if not settings.castbar then return end
    cast.active, cast.name, cast.elapsed, cast.dur, cast.done_at = true, name, 0, math.max(seconds or 1, 0.5), nil
    cast.fill:color(110, 190, 255)
    cast_place()
    cast_draw()
    if visible then cast_show(true) end
end

local function cast_end(ok)
    -- fire whatever was queued during the cast, after the cast recovery
    qstate.casting = false
    if qstate.cmd then
        local cmd = qstate.cmd
        coroutine.schedule(function()
            if qstate.cmd == cmd then
                qstate.cmd, qstate.b, qstate.i = nil, nil, nil
                C.run(cmd)
            end
        end, tonumber(settings.queue_delay) or 2.5)
    end
    if not cast.active then return end
    cast.active = false
    if ok then
        cast.elapsed = cast.dur
        cast_draw()
        cast.label:text(cast.name)
    else
        cast.fill:color(220, 80, 80)
        cast.label:text('Interrupted')
    end
    cast.done_at = ok and 0.3 or 0.8
end

-- called every 0.05s by the main loop
local function cast_step(dt)
    if cast.active then
        -- Fast Cast makes real casts shorter; hold at 97% until the game says it's done
        cast.elapsed = math.min(cast.elapsed + dt, cast.dur * 0.97)
        cast_draw()
    elseif cast.done_at then
        cast.done_at = cast.done_at - dt
        if cast.done_at <= 0 then
            cast.done_at = nil
            if not cast.testing then cast_show(false) end
        end
    end
end

---------------------------------------------------------------- target bar
local tgt = {icons = {}}
local debuffs = {}    -- debuffs[mob id] = {[status id] = {at, dur}}, landed by players
local mbuffs = {}     -- mbuffs[mob id] = {[status id] = {at, dur}}, buffs the mob gave itself
local mob_cast = {}   -- mob_cast[mob id] = {text, left}
local mob_target = {} -- mob_target[mob id] = id of whoever the mob last acted on
local aggro = {}      -- aggro[mob id] = wall.t when it last acted on your party
C.DEBUFF_ICONS = 10

local function create_target()
    tgt.name = new_box('', 2)
    tgt.name:bg_alpha(0) tgt.name:size(12) tgt.name:bold(true)
    tgt.name:stroke_width(2) tgt.name:stroke_alpha(255)
    tgt.bg = images.new({pos = {x = 0, y = 0}, size = {width = settings.tgt_w, height = 12},
                         texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    tgt.bg:color(15, 15, 22) tgt.bg:alpha(210)
    tgt.fill = images.new({pos = {x = 0, y = 0}, size = {width = 1, height = 8},
                           texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    for _, k in ipairs({'pct', 'info', 'cast', 'dist'}) do
        local b = new_box('', 1)
        b:bg_alpha(0) b:size(10) b:stroke_width(2) b:stroke_alpha(255)
        tgt[k] = b
    end
    tgt.cast:color(255, 170, 80)
    tgt.cbg = images.new({pos = {x = 0, y = 0}, size = {width = settings.tgt_w, height = 6},
                          texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    tgt.cbg:color(15, 15, 22) tgt.cbg:alpha(210)
    tgt.cfill = images.new({pos = {x = 0, y = 0}, size = {width = 1, height = 4},
                            texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    tgt.cfill:color(255, 150, 60)
    for i = 1, C.DEBUFF_ICONS do
        tgt.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 22, height = 22},
                                   texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
    end
    -- second row for the mob's own buffs, borders, and timers under each icon
    tgt.bicons, tgt.dfr, tgt.bfr, tgt.dtm, tgt.btm = {}, {}, {}, {}, {}
    tgt.dshow, tgt.bshow = {}, {}
    local function frame(file)
        return images.new({pos = {x = 0, y = 0}, size = {width = 24, height = 24},
                           texture = {path = C.ICON_DIR .. file, fit = false}, draggable = false})
    end
    local function timer()
        local b = new_box('', 0)
        b:bg_alpha(0) b:size(8) b:stroke_width(2) b:stroke_alpha(255)
        return b
    end
    for i = 1, C.DEBUFF_ICONS do
        tgt.bicons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 22, height = 22},
                                    texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        tgt.dfr[i] = frame('frame_debuff.png')
        tgt.bfr[i] = frame('frame_buff.png')
        tgt.dtm[i] = timer()
        tgt.btm[i] = timer()
        tgt.btm[i]:color(255, 225, 130)
    end
    tgt.ehandle = new_box('Effects (drag)', 3)
    tgt.ehandle:bg_color(C.col('bg')) tgt.ehandle:bg_alpha(215) tgt.ehandle:color(255, 225, 130)
end

local function target_place()
    local x, y, w = settings.tgt.x, settings.tgt.y, settings.tgt_w
    tgt.name:pos(x, y)
    tgt.bg:pos(x, y + 22) tgt.bg:size(w, 12)
    tgt.fill:pos(x + 2, y + 24)
    tgt.pct:pos(x + w + 6, y + 18)
    tgt.dist:pos(x, y + 36)
    tgt.info:pos(x + 72, y + 36)
    tgt.cast:pos(x, y + 52)
    tgt.cbg:pos(x, y + 68)
    tgt.cfill:pos(x + 1, y + 69)
    for i = 1, C.DEBUFF_ICONS do tgt.icons[i]:pos(x + (i - 1) * 25, y + 70) end
    tgt.icon_y = y + 70
end

local function target_show(on)
    for _, o in ipairs({tgt.name, tgt.bg, tgt.fill, tgt.pct, tgt.info, tgt.dist}) do
        if on then o:show() else o:hide() end
    end
    if not on then
        tgt.cast:hide() tgt.cbg:hide() tgt.cfill:hide()
        for i = 1, C.DEBUFF_ICONS do
            tgt.icons[i]:hide() tgt.bicons[i]:hide() tgt.dfr[i]:hide() tgt.bfr[i]:hide()
            tgt.dtm[i]:hide() tgt.btm[i]:hide()
            tgt.dshow[i], tgt.bshow[i] = nil, nil
        end
        tgt.ehandle:hide()
    end
end

local function in_party(id)
    local party = windower.ffxi.get_party() or {}
    for _, k in ipairs({'p0','p1','p2','p3','p4','p5','a10','a11','a12','a13','a14','a15','a20','a21','a22','a23','a24','a25'}) do
        local m = party[k]
        if m and m.mob and m.mob.id == id then return true end
    end
    return false
end

-- seconds left on an effect, or nil if its length isn't known
local function status_left(e)
    if not e or not e.dur then return nil end
    return e.dur - (wall.t - e.at)
end

local function status_row(tbl, icons, frames, timers, shown, y, x0)
    local list = {}
    for id in pairs(tbl or {}) do list[#list + 1] = id end
    table.sort(list)
    local n = 0
    for i = 1, C.DEBUFF_ICONS do
        local id = list[i]
        local path = id and game_icon('buff', id)
        shown[i] = nil
        if path then
            n = n + 1
            local x = x0 + (i - 1) * 25
            icons[i]:path(path) icons[i]:pos(x, y) icons[i]:show()
            frames[i]:pos(x - 1, y - 1) frames[i]:show()
            shown[i] = id
            local left = status_left(tbl[id])
            if left and left > 0 then
                timers[i]:text(left >= 60 and (math.floor(left / 60) .. 'm') or tostring(math.ceil(left)))
                timers[i]:pos(x + 2, y + 22)
                timers[i]:show()
            else
                timers[i]:hide()
            end
        else
            icons[i]:hide() frames[i]:hide() timers[i]:hide()
        end
    end
    return n
end

-- name of the target-bar icon under the mouse, for the tooltip
local function status_tip(x, y)
    if not visible or not settings.target then return nil end
    local t = windower.ffxi.get_mob_by_target('t')
    if not t then return nil end
    for _, set in ipairs({{tgt.icons, tgt.dshow, debuffs, 'Debuff'}, {tgt.bicons, tgt.bshow, mbuffs, 'Enemy buff'}}) do
        for i = 1, C.DEBUFF_ICONS do
            local id = set[2][i]
            if id and set[1][i]:hover(x, y) then
                local b = res.buffs[id]
                local text = (b and b.en or ('Status ' .. id)) .. '\n' .. set[4]
                local left = status_left((set[3][t.id] or {})[id])
                if left and left > 0 then text = text .. string.format(' - about %ds left', math.ceil(left)) end
                return text
            end
        end
    end
end

local function update_target()
    if not visible or not settings.target then target_show(false) return end
    local t = windower.ffxi.get_mob_by_target('t')
    local me = windower.ffxi.get_player()
    if G.moving and (not t or (me and t.id == me.id)) then
        t = {id = -1, name = 'Target bar (drag name)', hpp = 75, distance = 100, spawn_type = 16}
    end
    if not t or (me and t.id == me.id) then target_show(false) return end
    target_place()

    -- name color like FFXIV: yellow = unclaimed, red = yours/party, purple = someone else
    local is_mob = t.spawn_type == 16
    if is_mob then
        if not t.claim_id or t.claim_id == 0 then tgt.name:color(255, 225, 120)
        elseif in_party(t.claim_id) then tgt.name:color(255, 90, 90)
        else tgt.name:color(200, 130, 255) end
    elseif t.spawn_type == 1 or t.spawn_type == 13 or t.spawn_type == 14 then tgt.name:color(130, 200, 255)
    else tgt.name:color(150, 230, 150) end
    tgt.name:text((G.marks[t.id] and ('[' .. G.marks[t.id] .. '] ') or '') .. (t.name or ''))

    -- HP bar
    local hpp = t.hpp or 0
    local w = settings.tgt_w - 4
    tgt.fill:size(math.max(1, math.floor(w * hpp / 100)), 8)
    if hpp > 50 then tgt.fill:color(110, 210, 110)
    elseif hpp > 25 then tgt.fill:color(235, 200, 80)
    else tgt.fill:color(230, 80, 80) end
    tgt.pct:text(hpp .. '%')

    -- distance, colored by reach: green = melee, yellow = spells only, red = too far
    local d = math.sqrt(t.distance or 0)
    local size = t.model_size or 0
    tgt.dist:text(string.format('%.1fy', d))
    if d <= 4 + size then tgt.dist:color(120, 235, 120)
    elseif d <= 21 + size then tgt.dist:color(240, 220, 110)
    else tgt.dist:color(240, 110, 110) end

    -- claim, and who the mob is going after (target's target)
    local info = ''
    if is_mob and t.claim_id and t.claim_id ~= 0 then
        local c = windower.ffxi.get_mob_by_id(t.claim_id)
        info = 'Claimed by ' .. (c and c.name or '?')
    elseif is_mob then
        info = 'Unclaimed'
    end
    local tt = mob_target[t.id] and windower.ffxi.get_mob_by_id(mob_target[t.id])
    if tt and tt.name then info = info .. '   > ' .. tt.name .. (tt.hpp and (' ' .. tt.hpp .. '%') or '') end
    tgt.info:text(info)
    target_show(true)

    -- what the mob is readying or casting
    local mc = mob_cast[t.id]
    local casting = mc and mc.left > 0
    if casting then tgt.cast:text(mc.text) tgt.cast:show() else tgt.cast:hide() end
    if casting and settings.mob_castbar and mc.total then
        local done = math.max(0, math.min(1, 1 - mc.left / mc.total))
        tgt.cbg:size(settings.tgt_w, 6)
        tgt.cfill:size(math.max(1, math.floor((settings.tgt_w - 2) * done)), 4)
        tgt.cbg:show() tgt.cfill:show()
    else
        tgt.cbg:hide() tgt.cfill:hide()
    end
    local dy = (casting and settings.mob_castbar and mc.total) and 8 or 0

    -- debuffs (red border) on the first row, the mob's own buffs (gold border) below
    local ex, y1 = settings.tgt.x, tgt.icon_y + dy
    if settings.effects.own then ex, y1 = settings.effects.x, settings.effects.y + 22 end
    local dl, bl = debuffs[t.id], mbuffs[t.id]
    if G.moving then
        dl = {[2] = {at = wall.t, dur = 60}, [4] = {at = wall.t}}
        bl = {[37] = {at = wall.t, dur = 300}}
        tgt.ehandle:text(settings.effects.own and 'Effects (drag)  right-click: back to target bar' or 'Effects (drag)')
        tgt.ehandle:pos(ex, y1 - 22)
        tgt.ehandle:show()
    else
        tgt.ehandle:hide()
    end
    local n = status_row(dl, tgt.icons, tgt.dfr, tgt.dtm, tgt.dshow, y1, ex)
    status_row(bl, tgt.bicons, tgt.bfr, tgt.btm, tgt.bshow, n > 0 and (y1 + 36) or y1, ex)
end

-- count down mob casts (called every 0.1s)
local function target_step(dt)
    for id, mc in pairs(mob_cast) do
        mc.left = mc.left - dt
        if mc.left <= 0 then mob_cast[id] = nil end
    end
end

-- messages that mean a spell or ability did not land
C.RESISTED = {[75] = true, [85] = true, [156] = true, [284] = true, [653] = true,
                  [654] = true, [655] = true, [656] = true, [106] = true}
-- messages that name the status that landed (param = status id)
C.INFLICTED = {[236] = true, [237] = true, [268] = true, [271] = true, [242] = true, [277] = true}

-- skillchain messages: add_effect_message -> resulting property
C.SC_MSG = {[288] = 'Light', [289] = 'Darkness', [290] = 'Gravitation', [291] = 'Fragmentation',
                [292] = 'Distortion', [293] = 'Fusion', [294] = 'Compression', [295] = 'Liquefaction',
                [296] = 'Induration', [297] = 'Reverberation', [298] = 'Transfixion', [299] = 'Scission',
                [300] = 'Detonation', [301] = 'Impaction',
                [385] = 'Light', [386] = 'Darkness', [387] = 'Gravitation', [388] = 'Fragmentation',
                [389] = 'Distortion', [390] = 'Fusion', [391] = 'Compression', [392] = 'Liquefaction',
                [393] = 'Induration', [394] = 'Reverberation', [395] = 'Transfixion', [396] = 'Scission',
                [397] = 'Detonation', [398] = 'Impaction', [767] = 'Light', [768] = 'Darkness'}
-- messages that say the target gained a status (param = status id)
C.GAINS = {[186] = true, [194] = true, [205] = true, [230] = true, [266] = true, [280] = true, [319] = true}
C.WS_MISSED = {[188] = true, [189] = true, [75] = true}

local function track_action(act)
    local actor = act.actor_id
    local first = act.targets and act.targets[1]

    -- who each mob is going after, and which mobs are fighting your party
    if first and not in_party(actor) then
        local cat = act.category
        if cat == 1 or cat == 4 or cat == 7 or cat == 8 or cat == 11 then
            mob_target[actor] = first.id
            if in_party(first.id) then aggro[actor] = wall.t end
        end
    end

    -- weapon skills from your party leave the mob "resonating" for a skillchain
    if act.category == 3 and first and in_party(actor) then
        local a = first.actions and first.actions[1]
        if a and not C.WS_MISSED[a.message] then
            local result = C.SC_MSG[a.add_effect_message or 0]
            if result then
                resonance[first.id] = {props = {result}, at = wall.t}
            else
                local ws = res.weapon_skills[act.param]
                if ws then
                    local props = {}
                    for _, k in ipairs({'skillchain_a', 'skillchain_b', 'skillchain_c'}) do
                        if ws[k] and ws[k] ~= '' then props[#props + 1] = ws[k] end
                    end
                    resonance[first.id] = {props = props, at = wall.t}
                end
            end
        end
    end

    -- mob TP moves (category 7) and spells (category 8) starting
    if act.category == 7 or act.category == 8 then
        local a = act.targets and act.targets[1] and act.targets[1].actions and act.targets[1].actions[1]
        if act.param == 24931 and a then
            if act.category == 7 then
                local ab = res.monster_abilities and res.monster_abilities[a.param]
                if ab then mob_cast[actor] = {text = 'Readying ' .. ab.en, left = 3, total = 3} end
            else
                local sp = res.spells[a.param]
                if sp then
                    local ct = (sp.cast_time or 2) + 0.5
                    mob_cast[actor] = {text = 'Casting ' .. sp.en, left = ct, total = ct}
                end
            end
        elseif act.param == 28787 then
            mob_cast[actor] = nil
        end
    elseif act.category == 4 or act.category == 11 then
        mob_cast[actor] = nil
    end

    -- debuffs landed by any player (and trusts/pets) on monsters
    local am = windower.ffxi.get_mob_by_id(actor)
    local mob_actor = am and am.spawn_type == 16 and not in_party(actor)
    local cat = act.category
    if not mob_actor and (cat == 4 or cat == 3 or cat == 6 or cat == 14 or cat == 15) then
        local sp = cat == 4 and res.spells[act.param] or nil
        local ja = (cat == 6 or cat == 14 or cat == 15) and res.job_abilities[act.param] or nil
        local dur = (sp and sp.duration) or (ja and ja.duration) or nil
        for _, t in ipairs(act.targets or {}) do
            local tm = windower.ffxi.get_mob_by_id(t.id)
            if tm and tm.spawn_type == 16 then
                for _, a in ipairs(t.actions or {}) do
                    local st = nil
                    if C.INFLICTED[a.message] then st = a.param
                    elseif C.INFLICTED[a.add_effect_message or 0] then st = a.add_effect_param
                    elseif sp and sp.status and sp.targets and sp.targets.Enemy and not C.RESISTED[a.message] then st = sp.status end
                    if st and st > 0 then
                        debuffs[t.id] = debuffs[t.id] or {}
                        debuffs[t.id][st] = {at = wall.t, dur = dur}
                    end
                end
            end
        end
    end

    -- buffs a monster gives itself or another monster
    if mob_actor and (cat == 4 or cat == 11) then
        local sp = cat == 4 and res.spells[act.param] or nil
        for _, t in ipairs(act.targets or {}) do
            local tm = windower.ffxi.get_mob_by_id(t.id)
            if tm and tm.spawn_type == 16 then
                for _, a in ipairs(t.actions or {}) do
                    local st = nil
                    if C.GAINS[a.message] then st = a.param
                    elseif sp and sp.status and sp.targets and sp.targets.Self and not sp.targets.Enemy
                           and not C.RESISTED[a.message] then st = sp.status end
                    if st and st > 0 then
                        mbuffs[t.id] = mbuffs[t.id] or {}
                        mbuffs[t.id][st] = {at = wall.t, dur = sp and sp.duration or nil}
                    end
                end
            end
        end
    end
end

-- "effect wears off" and "defeated" messages
windower.register_event('action message', function(actor_id, target_id, actor_index, target_index, message_id, p1, p2, p3)
    if message_id == 204 or message_id == 206 then
        if debuffs[target_id] then debuffs[target_id][p1] = nil end
        if mbuffs[target_id] then mbuffs[target_id][p1] = nil end
    elseif message_id == 6 or message_id == 20 or message_id == 97 or message_id == 113 then
        debuffs[target_id] = nil
        mbuffs[target_id] = nil
        G.marks[target_id] = nil
        mob_cast[target_id] = nil
        mob_target[target_id] = nil
        aggro[target_id] = nil
        resonance[target_id] = nil
        if focus_id == target_id then focus_id = nil end
    end
end)

---------------------------------------------------------------- enemy list (like FFXIV's enmity list)
C.ENEMY_ROWS = 8
local en = {title = nil, rows = {}, bgs = {}, fills = {}, ids = {}}

local function bar_image(w, h)
    return images.new({pos = {x = 0, y = 0}, size = {width = w, height = h},
                       texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
end

local function create_enemies()
    en.title = new_box('Enemies', 3)
    en.title:bg_color(C.col('bg')) en.title:bg_alpha(220)
    en.title:stroke_width(1) en.title:stroke_alpha(200)
    for i = 1, C.ENEMY_ROWS do
        en.bgs[i] = bar_image(170, 4)
        en.bgs[i]:color(15, 15, 22) en.bgs[i]:alpha(210)
        en.fills[i] = bar_image(1, 4)
        en.marks = en.marks or {}
        en.marks[i] = bar_image(5, 18)
        local b = new_box('', 3)
        b:bg_color(C.col('bg')) b:bg_alpha(170)
        b:stroke_width(1) b:stroke_alpha(200)
        en.rows[i] = b
    end
end

local function enemies_show(on)
    if not on then
        en.title:hide()
        for i = 1, C.ENEMY_ROWS do en.rows[i]:hide() en.bgs[i]:hide() en.fills[i]:hide() en.marks[i]:hide() end
    end
end

local function update_enemies()
    if not visible or not settings.enemy_list then enemies_show(false) return end
    local me = windower.ffxi.get_mob_by_target('me')
    if not me then enemies_show(false) return end
    local cur = windower.ffxi.get_mob_by_target('t')
    local list = {}
    for _, m in pairs(windower.ffxi.get_mob_array()) do
        if m.spawn_type == 16 and m.valid_target and (m.hpp or 0) > 0 then
            local d = math.sqrt(m.distance or 0)
            local mine = m.claim_id and m.claim_id ~= 0 and in_party(m.claim_id)
            local hit_us = aggro[m.id] and (wall.t - aggro[m.id]) < 90
            if d <= 50 and (mine or hit_us) then list[#list + 1] = {mob = m, dist = d} end
        end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)

    local x, y = settings.enemy.x, settings.enemy.y
    if #list == 0 and G.moving then
        en.title:text('Enemies (drag)') en.title:pos(x, y) en.title:show()
        for i = 1, C.ENEMY_ROWS do en.rows[i]:hide() en.bgs[i]:hide() en.fills[i]:hide() en.marks[i]:hide() end
        en.ids = {}
        return
    end
    if #list == 0 then enemies_show(false) return end
    en.title:text('Enemies (' .. #list .. ')')
    en.title:pos(x, y)
    en.title:show()
    en.ids = {}
    for i = 1, C.ENEMY_ROWS do
        local e = list[i]
        local b = en.rows[i]
        if e then
            local m = e.mob
            en.ids[i] = m.id
            local is_target = cur and cur.id == m.id
            local mk = G.marks[m.id] and ('[' .. G.marks[m.id] .. ']') or ''
            b:text(string.format('%s%-16s %3d%%', is_target and '> ' or '  ', (mk .. (m.name or '')):sub(1, 16), m.hpp or 0))
            -- enmity marker: red = it's on you, yellow = on a party member, gray = no one yet
            local on = mob_target[m.id]
            if on == me.id then en.marks[i]:color(235, 60, 60)
            elseif on and in_party(on) then en.marks[i]:color(240, 200, 60)
            else en.marks[i]:color(120, 120, 130) end
            en.marks[i]:pos(x - 7, y + 22 + (i - 1) * 24)
            en.marks[i]:show()
            if is_target then b:color(255, 235, 150) else b:color(235, 238, 248) end
            local ry = y + 22 + (i - 1) * 24
            b:pos(x, ry)
            b:show()
            en.bgs[i]:pos(x, ry + 18) en.bgs[i]:show()
            local w = math.max(1, math.floor(170 * (m.hpp or 0) / 100))
            en.fills[i]:size(w, 4) en.fills[i]:pos(x, ry + 18)
            if (m.hpp or 0) > 50 then en.fills[i]:color(110, 210, 110)
            elseif (m.hpp or 0) > 25 then en.fills[i]:color(235, 200, 80)
            else en.fills[i]:color(230, 80, 80) end
            en.fills[i]:show()
        else
            b:hide() en.bgs[i]:hide() en.fills[i]:hide() en.marks[i]:hide()
        end
    end
end

-- click a row to target that enemy; returns true if the click was on the list
local function enemies_click(x, y)
    if not settings.enemy_list then return false end
    for i = 1, C.ENEMY_ROWS do
        if en.ids[i] and en.rows[i]:hover(x, y) then
            local m = windower.ffxi.get_mob_by_id(en.ids[i])
            if m then set_target(m) end
            return true
        end
    end
    return false
end

---------------------------------------------------------------- focus target
local fc = {grip = nil, name = nil, bg = nil, fill = nil}

local function create_focus()
    fc.grip = new_box('::', 3)
    fc.grip:color(180, 180, 180)
    fc.name = new_box('', 3)
    fc.name:bg_color(C.col('focus')) fc.name:bg_alpha(200)
    fc.name:stroke_width(1) fc.name:stroke_alpha(200)
    fc.bg = bar_image(200, 6)
    fc.bg:color(15, 15, 22) fc.bg:alpha(210)
    fc.fill = bar_image(1, 6)
end

local function focus_show(on)
    if not on then fc.grip:hide() fc.name:hide() fc.bg:hide() fc.fill:hide() end
end

local function update_focus()
    if visible and settings.focus_bar and G.moving and not focus_id then
        local x, y = settings.focus.x, settings.focus.y
        fc.name:text('Focus bar (drag the :: grip)') fc.name:color(230, 200, 255)
        fc.name:pos(x, y) fc.name:show()
        fc.bg:pos(x, y + 22) fc.bg:show()
        fc.fill:size(150, 6) fc.fill:pos(x, y + 22) fc.fill:show()
        fc.grip:pos(x - 22, y) fc.grip:show()
        return
    end
    if not visible or not settings.focus_bar or not focus_id then focus_show(false) return end
    local m = windower.ffxi.get_mob_by_id(focus_id)
    if not m or not m.valid_target or (m.hpp or 0) <= 0 then
        focus_id = nil
        focus_show(false)
        return
    end
    local x, y = settings.focus.x, settings.focus.y
    fc.name:text(string.format('Focus: %s%s   %d%%   %.1fy', G.marks[m.id] and ('[' .. G.marks[m.id] .. '] ') or '',
        m.name or '', m.hpp or 0, math.sqrt(m.distance or 0)))
    fc.name:color(230, 200, 255)
    fc.name:pos(x, y)
    fc.name:show()
    fc.bg:pos(x, y + 22) fc.bg:show()
    fc.fill:size(math.max(1, math.floor(200 * (m.hpp or 0) / 100)), 6)
    fc.fill:pos(x, y + 22)
    fc.fill:color(190, 130, 255)
    fc.fill:show()
    fc.grip:pos(x - 22, y)
    if settings.locked and not G.moving then fc.grip:hide() else fc.grip:show() end
end

-- 'focus' key: focus your current target, or clear it if it's already the focus
local function toggle_focus()
    local t = windower.ffxi.get_mob_by_target('t')
    local me = windower.ffxi.get_player()
    if t and me and t.id ~= me.id and t.id ~= focus_id then
        focus_id = t.id
        msg('Focus: ' .. (t.name or '?'))
    else
        focus_id = nil
    end
    update_focus()
end

local function target_focus()
    local m = focus_id and windower.ffxi.get_mob_by_id(focus_id)
    if m then set_target(m) end
end

---------------------------------------------------------------- hide my name (Nameless addon)
local function nameless_installed()
    return windower.file_exists(windower.windower_path .. 'addons/nameless/nameless.lua')
end

-- load or unload Nameless to match the setting. Nameless shows your name
-- again when it's unloaded.
local function apply_nameless(announce)
    if not nameless_installed() then return end
    if settings.hide_my_name then
        windower.send_command('lua load nameless')
        if announce then msg('Your name is hidden.') end
    else
        windower.send_command('lua unload nameless')
        if announce then msg('Your name is showing again.') end
    end
end

---------------------------------------------------------------- move mode
-- shows every box (with sample text when empty) so each can be dragged
function G.set_move(on)
    G.moving = on
    if on then
        cast.testing = true
        cast_start('Cast bar (drag this text)', 600)
        msg('Move mode: drag any box by its title, name or :: grip. //hy move again (or Options) when done.')
    else
        cast.testing = false
        cast_end(true)
        tgt.ehandle:hide()
        config.save(settings)
        msg('Move mode off. Positions saved.')
    end
    if refresh then refresh() end
    update_target() update_enemies() update_focus() G.update_gauge() G.update_cd() G.jr_trk_draw()
    if on and not G.rd.target then G.rd.target, G.rd.sample = {label = 'Find (drag title)', zid = -1}, true end
    if not on and G.rd.sample then G.rd.target, G.rd.sample = nil, nil G.rd_hide() end
    G.rd_draw()
end

---------------------------------------------------------------- options window
C.OPT_TABS = {'Keys', 'Bars', 'Targeting', 'Extras'}
C.OPT_ROWS = 16
local opt = {open = false, tab = 'Keys', scroll = 0, capture = nil,
             tabs = {}, rows = {}, panel = nil, close = nil, up = nil, down = nil, info = nil, title = nil,
             search = nil, filter = nil}

-- every action that can have a key, in the order shown on the Keys tab
local KEY_ACTIONS = {}
for r = 1, C.MAX_ROWS do
    for i = 1, C.SLOTS do
        KEY_ACTIONS[#KEY_ACTIONS + 1] = {label = 'Row ' .. r .. ' slot ' .. i, src = 'row ' .. r .. ' slot ' .. i}
    end
end
for _, a in ipairs({
    {label = 'Target next',     src = 'target next'},
    {label = 'Target previous', src = 'target prev'},
    {label = 'Drop target',     src = 'target clear'},
    {label = 'Row 1 next bar',  src = 'page up'},
    {label = 'Row 1 prev bar',  src = 'page down'},
    {label = 'Open editor',     src = 'editor'},
    {label = 'Open options',    src = 'options'},
    {label = 'Set focus target', src = 'focus'},
    {label = 'Target focus',    src = 'focus target'},
    {label = 'Hide all Hydaelyn', src = 'hide ui'},
    {label = 'Item search',     src = 'items'},
    {label = 'Character',       src = 'character'},
    {label = 'Mounts',          src = 'mounts'},
    {label = 'Journal',         src = 'journal'},
    {label = 'My map',          src = 'map'},
    {label = 'Timers',          src = 'timers'},
    {label = 'Currency',        src = 'currency'},
    {label = 'Emotes',          src = 'emotes'},
    {label = 'Crafting log',    src = 'crafting'},
    {label = 'Teleport',        src = 'teleport'},
    {label = 'Places',          src = 'places'},
    {label = 'Pull countdown',  src = 'countdown'},
    {label = 'Mark target 1',   src = '//hy mark 1'},
    {label = 'Mark target 2',   src = '//hy mark 2'},
    {label = 'Mark target 3',   src = '//hy mark 3'},
    {label = 'Clear target mark', src = '//hy mark clear'},
    {label = 'Target next mark', src = '//hy mark next'},
}) do KEY_ACTIONS[#KEY_ACTIONS + 1] = a end

local function keys_for(src)
    local out = {}
    for combo, act in pairs(keymap) do
        if act.src and act.src:lower() == src then out[#out + 1] = combo end
    end
    table.sort(out, function(a, b) return #a < #b or (#a == #b and a < b) end)
    return out
end

local function clear_key(src)
    for combo, act in pairs(keymap) do
        if act.src and act.src:lower() == src then keymap[combo] = nil end
    end
    rebuild_key_index()
    save_keys()
    refresh()
end

-- one key per action: the new key replaces the old one, and takes the key
-- away from whatever had it before
local function assign_key(src, combo)
    local old = keymap[combo]
    if old and old.src and old.src:lower() ~= src then
        msg(pretty_key(combo) .. ' was "' .. old.src .. '", now "' .. src .. '"')
    end
    for c, act in pairs(keymap) do
        if act.src and act.src:lower() == src then keymap[c] = nil end
    end
    local act = parse_action(src)
    act.src = src
    keymap[combo] = act
    rebuild_key_index()
    save_keys()
    refresh()
end

-- settings shown on the other tabs: label, value text, change(dir)
local function cycle_num(key, lo, hi, step)
    return function(dir)
        local v = (tonumber(settings[key]) or lo) + dir * step
        if v > hi then v = lo elseif v < lo then v = hi end
        settings[key] = v
    end
end
local function flip(key) return function() settings[key] = not settings[key] end end
local function onoff(key) return function() return settings[key] and 'On' or 'Off' end end
local function num(key) return function() return tostring(settings[key]) end end

local OPT_ITEMS = {
    Bars = {
        {label = 'Rows on screen',      value = num('shown'),     change = cycle_num('shown', 1, C.MAX_ROWS, 1)},
        {label = 'Row 1 shows bar',     value = function() return C.bar_name(row_base(1)) end, change = cycle_num('row1', 1, C.MAX_BARS, 1)},
        {label = 'Row 2 shows bar',     value = function() return C.bar_name(row_base(2)) end, change = cycle_num('row2', 1, C.MAX_BARS, 1)},
        {label = 'Row 3 shows bar',     value = function() return C.bar_name(row_base(3)) end, change = cycle_num('row3', 1, C.MAX_BARS, 1)},
        {label = 'Row 4 shows bar',     value = function() return C.bar_name(row_base(4)) end, change = cycle_num('row4', 1, C.MAX_BARS, 1)},
        {label = 'Row 5 shows bar',     value = function() return C.bar_name(row_base(5)) end, change = cycle_num('row5', 1, C.MAX_BARS, 1)},
        {label = 'Icons',               value = onoff('icons'),   change = flip('icons')},
        {label = 'Icon size',           value = num('icon_size'), change = cycle_num('icon_size', 24, 80, 4)},
        {label = 'Names under icons',   value = onoff('names'),   change = flip('names')},
        {label = 'Name size',           value = num('name_size'), change = cycle_num('name_size', 7, 16, 1)},
        {label = 'FFXI status icons',   value = onoff('game_icons'), change = flip('game_icons')},
        {label = 'Lock bars (no grips)', value = onoff('locked'), change = flip('locked')},
        {label = 'Own bars per sub job', value = onoff('sub_bars'), change = flip('sub_bars')},
    },
    Targeting = {
        {label = 'Tab picks',
         value = function() return settings.tab_mode == 'nearest' and 'Nearest' or 'In front' end,
         change = function() settings.tab_mode = settings.tab_mode == 'nearest' and 'front' or 'nearest' end},
        {label = 'View cone (each side)', value = function() return settings.front_angle .. ' deg' end,
         change = cycle_num('front_angle', 10, 180, 5)},
        {label = 'Tab range',            value = function() return settings.range .. ' yalms' end,
         change = cycle_num('range', 5, 50, 1)},
        {label = 'Escape drops target',  value = onoff('esc_clear'),  change = flip('esc_clear')},
        {label = 'Heals/buffs go to',
         value = function() return settings.smart_heal and 'Target or me' or 'Party cursor' end,
         change = flip('smart_heal')},
        {label = 'Undo lock-on after Tab', value = onoff('tab_unlock'), change = flip('tab_unlock')},
    },
    Extras = {
        {label = 'Cooldown timers',      value = onoff('cooldowns'), change = flip('cooldowns')},
        {label = 'Gray out unusable',    value = onoff('dim'),       change = flip('dim')},
        {label = 'Glow on missing buffs', value = onoff('reminders'), change = flip('reminders')},
        {label = 'Cast bar',             value = onoff('castbar'),   change = flip('castbar')},
        {label = 'Target bar',           value = onoff('target'),    change = flip('target')},
        {label = 'Enemy list',           value = onoff('enemy_list'), change = flip('enemy_list')},
        {label = 'Focus bar',            value = onoff('focus_bar'), change = flip('focus_bar')},
        {label = 'WS ready / chain glow', value = onoff('ws_helper'), change = flip('ws_helper')},
        {label = 'Queue during casts',   value = onoff('queue'),     change = flip('queue')},
        {label = 'Fade out of combat',   value = onoff('combat_fade'), change = flip('combat_fade')},
        {label = 'Faded bars show',      value = function() return settings.fade_alpha .. '%' end,
         change = cycle_num('fade_alpha', 10, 80, 10)},
        {label = 'Look',                 value = function() return settings.theme == 'blue' and 'Blue (FFXI)' or 'Dark (FFXIV)' end,
         change = function()
             settings.theme = (settings.theme == 'blue') and 'dark' or 'blue'
             config.save(settings)
             msg('Switching look...')
             windower.send_command('lua r hydaelyn')
         end},
        {label = 'Find map size',        value = function() return (settings.map_size or 300) .. 'px' end,
         change = function()
             local n = (tonumber(settings.map_size) or 300) + 60
             if n > 900 then n = 240 end
             settings.map_size = n config.save(settings) G.rd_draw()
         end},
        {label = 'Low HP warning',
         value = function() return (tonumber(settings.warn_hp) or 0) > 0 and (settings.warn_hp .. '%') or 'Off' end,
         change = function()
             local steps = {0, 20, 30, 40, 50}
             local cur, nxt = tonumber(settings.warn_hp) or 0, 0
             for i, v in ipairs(steps) do if v == cur then nxt = steps[i % #steps + 1] end end
             settings.warn_hp = nxt config.save(settings)
         end},
        {label = 'Buff warnings',
         value = function() return (settings.warn_buffs or '') ~= '' and settings.warn_buffs:sub(1, 14) or 'Off' end,
         change = function()
             settings.warn_buffs = (settings.warn_buffs or '') ~= '' and '' or 'Refresh,Haste'
             config.save(settings)
             msg('Pick buffs with //hy warn buffs Refresh,Haste,Protect')
         end},
        {label = 'Your status + timers', value = onoff('my_status'),
         change = function() settings.my_status = not settings.my_status config.save(settings) G.ms_draw() end},
        {label = 'Pet bar',              value = onoff('pet_bar'),
         change = function() settings.pet_bar = not settings.pet_bar config.save(settings) G.pb_draw() end},
        {label = 'Menu bar',             value = onoff('menu_bar'),
         change = function() settings.menu_bar = not settings.menu_bar config.save(settings) G.mb_draw() end},
        {label = 'Experience bar',       value = onoff('exp_bar'),
         change = function() settings.exp_bar = not settings.exp_bar config.save(settings) G.xp_draw() end},
        {label = 'Quest tracker',        value = onoff('quest_tracker'),
         change = function() settings.quest_tracker = not settings.quest_tracker config.save(settings) G.jr_trk_draw() end},
        {label = 'Job gauge + SP ready', value = onoff('job_gauge'), change = flip('job_gauge')},
        {label = 'Cooldown list',        value = onoff('cd_list'),   change = flip('cd_list')},
        {label = 'Damage numbers',       value = onoff('flytext'),   change = flip('flytext')},
        {label = 'Enemy cast bar',       value = onoff('mob_castbar'), change = flip('mob_castbar')},
        {label = 'Job/status icon packs', value = onoff('xivparty_icons'),
         change = function() settings.xivparty_icons = not settings.xivparty_icons C.xivp_cache = {}
                             icon_cache = {} config.save(settings) refresh() update_target() G.char_draw() end},
        {label = 'Hide my name',
         value = function()
             if not nameless_installed() then return 'Need Nameless' end
             return settings.hide_my_name and 'On' or 'Off'
         end,
         change = function()
             if not nameless_installed() then
                 msg('Hide my name uses the Nameless addon. Put it in Windower4/addons/nameless/')
                 msg('(github.com/gtkashi/nameless), then click this again.')
                 return
             end
             settings.hide_my_name = not settings.hide_my_name
             apply_nameless(true)
         end},
        {label = 'Queue wait after cast', value = function() return string.format('%.1fs', settings.queue_delay) end,
         change = function(dir)
             local v = (tonumber(settings.queue_delay) or 2.5) + dir * 0.5
             if v > 4 then v = 0.5 elseif v < 0.5 then v = 4 end
             settings.queue_delay = v
         end},
        {label = 'Move boxes (all)',
         value = function() return G.moving and 'Moving' or 'Click' end,
         change = function() G.set_move(not G.moving) end},
        {label = 'Save layout',
         value = function() return (settings.layout and settings.layout ~= '') and settings.layout:sub(1, 12) or 'Click' end,
         change = function() G.ly_cmd({'save', settings.layout or ''}) end},
        {label = 'Save as new layout',   value = function() return 'Click' end,
         change = function() G.ly_cmd({'save'}) end},
        {label = 'Switch layout',        value = function() return 'Next' end,
         change = function() G.ly_cmd({'next'}) end},
        {label = 'Show cast bar to move it',
         value = function() return cast.testing and 'Shown' or 'Click' end,
         change = function()
             cast.testing = not cast.testing
             if cast.testing then cast_start('Cast bar (drag this text to move it)', 30) else cast_end(true) end
         end},
    },
}

-- split the long tabs into titled sections (a header row is {header = 'Name'})
C.OPT_SECTIONS = {
    Bars = {
        {'Rows', {'Rows on screen', 'Row 1 shows bar', 'Row 2 shows bar', 'Row 3 shows bar',
                  'Row 4 shows bar', 'Row 5 shows bar', 'Lock bars (no grips)',
                  'Own bars per sub job'}},
        {'Icons', {'Icons', 'Icon size', 'Names under icons', 'Name size', 'FFXI status icons'}},
    },
    Extras = {
        {'Hotbars', {'Cooldown timers', 'Gray out unusable', 'Glow on missing buffs', 'WS ready / chain glow',
                     'Queue during casts', 'Queue wait after cast', 'Fade out of combat', 'Faded bars show'}},
        {'Target and enemies', {'Target bar', 'Enemy list', 'Focus bar', 'Enemy cast bar', 'Damage numbers'}},
        {'Your info', {'Cast bar', 'Your status + timers', 'Low HP warning', 'Buff warnings', 'Pet bar', 'Job gauge + SP ready', 'Cooldown list', 'Menu bar', 'Experience bar', 'Quest tracker'}},
        {'Look', {'Look', 'Job/status icon packs', 'Hide my name', 'Find map size'}},
        {'Moving boxes', {'Move boxes (all)', 'Show cast bar to move it', 'Save layout', 'Save as new layout', 'Switch layout'}},
    },
}
for tab, secs in pairs(C.OPT_SECTIONS) do
    local by, used, out = {}, {}, {}
    for _, it in ipairs(OPT_ITEMS[tab]) do by[it.label] = it end
    for _, sec in ipairs(secs) do
        out[#out + 1] = {header = sec[1]}
        for _, l in ipairs(sec[2]) do
            if by[l] then out[#out + 1] = by[l] used[l] = true end
        end
    end
    local other = false
    for _, it in ipairs(OPT_ITEMS[tab]) do
        if not used[it.label] then
            if not other then out[#out + 1] = {header = 'Other'} other = true end
            out[#out + 1] = it
        end
    end
    OPT_ITEMS[tab] = out
end

local function create_options()
    opt.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                            texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    opt.title = ffxi_title('Hydaelyn Options')
    opt.search = ffxi_text(new_box('', 3))
    opt.search:bg_color(C.col('search')) opt.search:bg_alpha(235)
    for i, t in ipairs(C.OPT_TABS) do opt.tabs[i] = ffxi_button(new_box(t, 4)) end
    for i = 1, C.OPT_ROWS do opt.rows[i] = ffxi_text(new_box('', 3)) end
    opt.close = ffxi_button(new_box(' X ', 4))
    opt.close:bold(true)
    opt.up   = ffxi_button(new_box(' Up ', 4))
    opt.down = ffxi_button(new_box(' Down ', 4))
    opt.info = ffxi_text(new_box('', 4))
end

local function options_show(on)
    local all = {opt.panel, opt.title, opt.close, opt.up, opt.down, opt.info, opt.search}
    for _, b in ipairs(opt.tabs) do all[#all + 1] = b end
    for _, b in ipairs(opt.rows) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
end

local function opt_items()
    local items = opt.tab == 'Keys' and KEY_ACTIONS or (OPT_ITEMS[opt.tab] or {})
    if not opt.filter then return items end
    local f, out = opt.filter:lower(), {}
    for _, it in ipairs(items) do
        if it.label and it.label:lower():find(f, 1, true) then out[#out + 1] = it end
    end
    return out
end

local function draw_options()
    if not opt.open then return end
    local x, y = settings.options.x, settings.options.y
    opt.panel:pos(x - 10, y - 10)
    opt.title:pos(x - 4, y - 6)
    opt.close:pos(x + 352, y - 5)
    local cx = x
    for i, t in ipairs(C.OPT_TABS) do
        opt.tabs[i]:text(' ' .. t .. ' ')
        opt.tabs[i]:pos(cx, y + 30)
        ffxi_tab(opt.tabs[i], t == opt.tab)
        cx = cx + (#t + 2) * 7 + 14
    end
    local stext = opt.filter or ''
    if typing == 'options' then
        opt.search:text(string.format('%-46s', 'Find: ' .. stext .. '_'))
        opt.search:color(255, 255, 255)
    elseif stext ~= '' then
        opt.search:text(string.format('%-46s', 'Find: ' .. stext))
        opt.search:color(255, 235, 150)
    else
        opt.search:text(string.format('%-46s', 'Search...'))
        opt.search:color(140, 150, 185)
    end
    opt.search:pos(x, y + 60)

    local items = opt_items()
    local max_scroll = math.max(0, #items - C.OPT_ROWS)
    if opt.scroll > max_scroll then opt.scroll = max_scroll end
    if opt.scroll < 0 then opt.scroll = 0 end
    for r = 1, C.OPT_ROWS do
        local it = items[opt.scroll + r]
        local line = ''
        local row = opt.rows[r]
        row:bg_alpha(0)
        row:color(235, 238, 248)
        if it and it.header then
            local h = '-- ' .. it.header .. ' '
            line = h .. string.rep('-', 38 - #h)
            row:color(C.col('accent'))
        elseif it then
            local val
            if opt.tab == 'Keys' then
                if opt.capture == it.src then
                    val = 'press a key...'
                    row:bg_color(C.col('hl')) row:bg_alpha(190) row:color(255, 255, 255)
                else
                    local ks = keys_for(it.src)
                    local shown = {}
                    for k = 1, math.min(2, #ks) do shown[#shown + 1] = pretty_key(ks[k]) end
                    val = #shown > 0 and table.concat(shown, ' ') or '-'
                end
            else
                val = it.value()
            end
            line = string.format('%-24s %14s', it.label, val)
        end
        row:text(string.format('%-39s', line))
        row:pos(x, y + 90 + (r - 1) * 20)
    end

    local by = y + 90 + C.OPT_ROWS * 20 + 6
    opt.up:pos(x, by)
    opt.down:pos(x + 50, by)
    local hint
    if opt.tab == 'Keys' then
        hint = opt.capture and 'Press the new key (with Shift/Ctrl/Alt if you want).\nEscape cancels. Backspace removes the key.'
                            or 'Click an action, then press its new key.\nRight-click an action to remove its key.'
    else
        hint = 'Left-click a setting to change it.\nRight-click to go back.'
    end
    opt.info:text(hint)
    opt.info:pos(x, by + 26)
end

local function options_open(on)
    opt.open = on
    opt.capture = nil
    if not on and typing == 'options' then typing = nil end
    if on then
        opt.scroll = 0
        options_show(true)
        draw_options()
        if LAYER.raise then LAYER.raise('options') end
    else
        options_show(false)
    end
end

local function options_toggle() options_open(not opt.open) end

-- after a setting changes: save it and redraw what it affects
local function options_changed()
    config.save(settings)
    icon_cache = {}
    if not settings.target then target_show(false) end
    if not settings.enemy_list then enemies_show(false) end
    if not settings.focus_bar then focus_show(false) end
    refresh()
    apply_visible()
    draw_options()
end

-- mouse inside the options window; returns true if it used the click
local function options_mouse(type, x, y, delta)
    if not opt.open then return false end
    if type == 10 then
        for _, b in ipairs(opt.rows) do
            if b:hover(x, y) then
                opt.scroll = opt.scroll + (delta > 0 and -3 or 3)
                draw_options()
                return true
            end
        end
        return false
    end
    if type ~= 1 and type ~= 4 then return false end
    local right = type == 4
    if opt.close:hover(x, y) then options_open(false) return true end
    if opt.search:hover(x, y) then
        if right then opt.filter = nil opt.scroll = 0 typing = nil else typing = 'options' opt.capture = nil end
        draw_options()
        return true
    end
    for i, t in ipairs(C.OPT_TABS) do
        if opt.tabs[i]:hover(x, y) then
            opt.tab, opt.scroll, opt.capture = t, 0, nil
            draw_options()
            return true
        end
    end
    if opt.up:hover(x, y) then opt.scroll = opt.scroll - C.OPT_ROWS draw_options() return true end
    if opt.down:hover(x, y) then opt.scroll = opt.scroll + C.OPT_ROWS draw_options() return true end
    local items = opt_items()
    for r = 1, C.OPT_ROWS do
        if opt.rows[r]:hover(x, y) then
            local it = items[opt.scroll + r]
            if it and not it.header then
                if opt.tab == 'Keys' then
                    if right then
                        clear_key(it.src)
                        opt.capture = nil
                    else
                        opt.capture = (opt.capture == it.src) and nil or it.src
                    end
                    draw_options()
                else
                    it.change(right and -1 or 1)
                    options_changed()
                end
            end
            return true
        end
    end
    -- clicks anywhere else on the panel do nothing but don't reach the game
    return opt.panel:hover(x, y)
end

---------------------------------------------------------------- item search (like FFXIV's Search for Item)
-- One window that finds an item in every bag you have: inventory, wardrobes,
-- satchel/sack/case and your Mog House storage.
C.BAGS = {
    {key = 'inventory', name = 'Inventory', group = 'Carry', short = 'Inv'},
    {key = 'temporary', name = 'Temporary', group = 'Carry', short = ''},
    {key = 'satchel',   name = 'Satchel',   group = 'Carry', short = 'Satchel'},
    {key = 'sack',      name = 'Sack',      group = 'Carry', short = 'Sack'},
    {key = 'case',      name = 'Case',      group = 'Carry', short = 'Case'},
    {key = 'wardrobe',  name = 'Wardrobe',  group = 'Wardrobe', short = 'W1'},
    {key = 'wardrobe2', name = 'Wardrobe 2', group = 'Wardrobe', short = 'W2'},
    {key = 'wardrobe3', name = 'Wardrobe 3', group = 'Wardrobe', short = 'W3'},
    {key = 'wardrobe4', name = 'Wardrobe 4', group = 'Wardrobe', short = 'W4'},
    {key = 'wardrobe5', name = 'Wardrobe 5', group = 'Wardrobe', short = 'W5'},
    {key = 'wardrobe6', name = 'Wardrobe 6', group = 'Wardrobe', short = 'W6'},
    {key = 'wardrobe7', name = 'Wardrobe 7', group = 'Wardrobe', short = 'W7'},
    {key = 'wardrobe8', name = 'Wardrobe 8', group = 'Wardrobe', short = 'W8'},
    {key = 'safe',      name = 'Mog Safe',  group = 'Mog House', short = 'Safe'},
    {key = 'safe2',     name = 'Mog Safe 2', group = 'Mog House', short = 'Safe2'},
    {key = 'storage',   name = 'Storage',   group = 'Mog House', short = 'Storage'},
    {key = 'locker',    name = 'Mog Locker', group = 'Mog House', short = 'Locker'},
    {key = 'recycle',   name = 'Recycle Bin', group = 'Bin', short = 'Bin'},
}
C.INV_TABS = {'All', 'Carry', 'Wardrobe', 'Mog House', 'Furniture', 'Bin'}
C.FURNITURE_TYPES = {[10] = true, [12] = true, [14] = true}  -- furnishing, flowerpot, mannequin
C.INV_ROWS = 16
G.inv = {open = false, tab = 'All', filter = nil, scroll = 0, list = {}, sel = nil,
         rows = {}, icons = {}, tabs = {}, built_at = -99}

-- gathers every item you own into {id, name, total, where = {{bag name, count, group}}}
function G.inv_build()
    local all = windower.ffxi.get_items() or {}
    local byid, list = {}, {}
    G.inv.space = {}
    for _, bag in ipairs(C.BAGS) do
        local b = all[bag.key]
        if type(b) == 'table' and b.enabled ~= false and bag.short ~= '' then
            local used = 0
            for _, it in pairs(b) do if type(it) == 'table' and (it.id or 0) > 0 then used = used + 1 end end
            if (b.max or 0) > 0 then
                G.inv.space[#G.inv.space + 1] = {group = bag.group, short = bag.short, used = used, max = b.max}
            end
        end
        if type(b) == 'table' and b.enabled ~= false then
            for _, it in pairs(b) do
                if type(it) == 'table' and it.id and it.id > 0 and (it.count or 0) > 0 then
                    local e = byid[it.id]
                    if not e then
                        local r = res.items[it.id]
                        e = {id = it.id, name = r and r.en or ('Item ' .. it.id),
                             long = r and r.enl or '', total = 0, where = {}, bags = {},
                             furn = r and C.FURNITURE_TYPES[r.type] or false}
                        byid[it.id] = e
                        list[#list + 1] = e
                    end
                    e.total = e.total + it.count
                    if not e.bags[bag.name] then
                        e.bags[bag.name] = {name = bag.name, group = bag.group, count = 0}
                        e.where[#e.where + 1] = e.bags[bag.name]
                    end
                    e.bags[bag.name].count = e.bags[bag.name].count + it.count
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    G.inv.list = list
    G.inv.built_at = wall.t
end

-- items that match the tab and the search text
function G.inv_shown()
    local f = G.inv.filter and G.inv.filter:lower()
    local out = {}
    for _, e in ipairs(G.inv.list) do
        local tab_ok = G.inv.tab == 'All' or (G.inv.tab == 'Furniture' and e.furn)
        if not tab_ok and G.inv.tab ~= 'Furniture' then
            for _, w in ipairs(e.where) do if w.group == G.inv.tab then tab_ok = true end end
        end
        if tab_ok and (not f or e.name:lower():find(f, 1, true) or e.long:lower():find(f, 1, true)) then
            out[#out + 1] = e
        end
    end
    return out
end

-- "Inv 72/80  Satchel 10/80 ..." for the bags on this tab, 2 lines at most
function G.inv_space_text()
    local tab = G.inv.tab
    local parts = {}
    for _, sp in ipairs(G.inv.space or {}) do
        local show = (tab == sp.group) or ((tab == 'All' or tab == 'Furniture') and sp.group == 'Carry')
        if show then
            parts[#parts + 1] = sp.short .. ' ' .. sp.used .. '/' .. sp.max .. ((sp.max - sp.used <= 5) and '!' or '')
        end
    end
    local lines, cur = {}, ''
    for _, p in ipairs(parts) do
        if #cur + #p + 2 > 46 then lines[#lines + 1] = cur cur = p
        else cur = (cur == '' and p) or (cur .. '  ' .. p) end
    end
    if cur ~= '' then lines[#lines + 1] = cur end
    while #lines > 2 do table.remove(lines) end
    return table.concat(lines, '\n')
end

-- what a hotbar slot does with an item: use it, or for gear with charges
-- (Warp Ring and friends) equip it, wait, then use it
function G.inv_slot(e)
    local r = res.items[e.id]
    local name = e.name
    if r and (r.category == 'Armor' or r.category == 'Weapon') then
        local slot = nil
        for k in pairs(r.slots or {}) do
            if type(k) == 'number' and (not slot or k < slot) then slot = k end
        end
        local names = {[0] = 'main', 'sub', 'range', 'ammo', 'head', 'body', 'hands', 'legs', 'feet',
                       'neck', 'waist', 'ear1', 'ear2', 'ring1', 'ring2', 'back'}
        if slot and names[slot] then
            local wait = tonumber(r.cast_delay) or 10
            return {label = make_label(name),
                    cmd = '/equip ' .. names[slot] .. ' "' .. name .. '" | /wait ' .. (wait + 1) ..
                          ' | /item "' .. name .. '" <me>'}
        end
    end
    local tg = '<me>'
    if r and r.targets and (r.targets.Enemy or r.targets.Party or r.targets.Ally) then tg = pick_target(r.targets) end
    return {label = make_label(name), cmd = '/item "' .. name .. '" ' .. tg}
end

function G.inv_create()
    local v = G.inv
    v.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                          texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    v.title = ffxi_title('Item Search')
    v.close = ffxi_button(new_box(' X ', 4))
    v.close:bold(true)
    v.search = ffxi_text(new_box('', 3))
    v.search:bg_color(C.col('search')) v.search:bg_alpha(235)
    for i, t in ipairs(C.INV_TABS) do v.tabs[i] = ffxi_button(new_box(t, 4)) end
    for i = 1, C.INV_ROWS do
        v.rows[i] = ffxi_text(new_box('', 3))
        v.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 18, height = 18},
                                 texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
    end
    v.up   = ffxi_button(new_box(' Up ', 4))
    v.down = ffxi_button(new_box(' Down ', 4))
    v.info = ffxi_text(new_box('', 4))
end

function G.inv_show(on)
    local v = G.inv
    local all = {v.panel, v.title, v.close, v.search, v.up, v.down, v.info}
    for _, b in ipairs(v.tabs) do all[#all + 1] = b end
    for _, b in ipairs(v.rows) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
    if not on then for _, b in ipairs(v.icons) do b:hide() end end
end

function G.inv_draw()
    local v = G.inv
    if not v.open then return end
    local x, y = settings.items.x, settings.items.y
    v.panel:pos(x - 10, y - 10)
    v.title:pos(x - 4, y - 6)
    v.close:pos(x + 352, y - 5)
    local cx = x
    for i, t in ipairs(C.INV_TABS) do
        v.tabs[i]:pos(cx, y + 30)
        ffxi_tab(v.tabs[i], t == v.tab)
        cx = cx + #t * 7 + 14
    end
    local stext = v.filter or ''
    if typing == 'items' then
        v.search:text(string.format('%-46s', 'Find: ' .. stext .. '_')) v.search:color(255, 255, 255)
    elseif stext ~= '' then
        v.search:text(string.format('%-46s', 'Find: ' .. stext)) v.search:color(255, 235, 150)
    else
        v.search:text(string.format('%-46s', 'Click here and type an item name...')) v.search:color(140, 150, 185)
    end
    v.search:pos(x, y + 60)

    local shown = G.inv_shown()
    local max_scroll = math.max(0, #shown - C.INV_ROWS)
    if v.scroll > max_scroll then v.scroll = max_scroll end
    if v.scroll < 0 then v.scroll = 0 end
    for r = 1, C.INV_ROWS do
        local e = shown[v.scroll + r]
        local row = v.rows[r]
        local ry = y + 90 + (r - 1) * 20
        if e then
            local places = {}
            for _, w in ipairs(e.where) do places[#places + 1] = w.name end
            local where = table.concat(places, ', ')
            if #where > 14 then where = where:sub(1, 13) .. '~' end
            row:text(string.format('%-20s %5s %-14s', e.name:sub(1, 20), 'x' .. e.total, where))
            local path = game_icon('item', e.id)
            if path then v.icons[r]:path(path) v.icons[r]:pos(x, ry + 1) v.icons[r]:show() else v.icons[r]:hide() end
        else
            row:text(string.format('%-41s', ''))
            v.icons[r]:hide()
        end
        row:pos(x + 22, ry)
        if e and v.sel == e.id then
            row:bg_color(C.col('hl')) row:bg_alpha(190) row:color(255, 255, 255)
        else
            row:bg_alpha(0) row:color(235, 238, 248)
        end
    end

    local by = y + 90 + C.INV_ROWS * 20 + 8
    v.up:pos(x, by)
    v.down:pos(x + 50, by)
    -- details of the picked item: every bag it's in
    local text
    local pick
    for _, e in ipairs(v.list) do if e.id == v.sel then pick = e end end
    if pick then
        local parts = {}
        for _, w in ipairs(pick.where) do parts[#parts + 1] = w.name .. ' ' .. w.count end
        local line = table.concat(parts, ', ')
        if #line > 46 then line = line:sub(1, 45) .. '~' end
        text = pick.name:sub(1, 30) .. '  (' .. pick.total .. ' total)\n' .. line
    else
        text = string.format('%d found. Click for details, drag to a hotbar.', #shown)
    end
    local sp = G.inv_space_text()
    if sp ~= '' then text = text .. '\n' .. sp end
    v.info:text(text)
    v.info:pos(x, by + 26)
end

function G.inv_open(on)
    local v = G.inv
    v.open = on
    if not on and typing == 'items' then typing = nil end
    if on then
        G.inv_build()
        v.scroll, v.sel = 0, nil
        G.inv_show(true)
        G.inv_draw()
        if LAYER.raise then LAYER.raise('items') end
    else
        G.inv_show(false)
    end
end

-- mouse in the item search window; returns true if it used the event
function G.inv_mouse(type, x, y, delta)
    local v = G.inv
    if not v.open then return false end
    if type == 10 then
        if v.panel:hover(x, y) then
            v.scroll = v.scroll + (delta > 0 and -3 or 3)
            G.inv_draw()
            return true
        end
        return false
    end
    if type ~= 1 and type ~= 4 then return false end
    local right = type == 4
    if v.close:hover(x, y) then G.inv_open(false) return true end
    if v.search:hover(x, y) then
        if right then v.filter, v.scroll = nil, 0 typing = nil else typing = 'items' end
        G.inv_draw()
        return true
    end
    for i, t in ipairs(C.INV_TABS) do
        if v.tabs[i]:hover(x, y) then v.tab, v.scroll = t, 0 G.inv_draw() return true end
    end
    if v.up:hover(x, y) then v.scroll = v.scroll - C.INV_ROWS G.inv_draw() return true end
    if v.down:hover(x, y) then v.scroll = v.scroll + C.INV_ROWS G.inv_draw() return true end
    local shown = G.inv_shown()
    for r = 1, C.INV_ROWS do
        if v.rows[r]:hover(x, y) or v.icons[r]:hover(x, y) then
            local e = shown[v.scroll + r]
            if e then
                v.sel = e.id
                if not right then v.press = {e = e, x = x, y = y, moved = false} end
            end
            G.inv_draw()
            return true
        end
    end
    return v.panel:hover(x, y)
end

---------------------------------------------------------------- character window (like FFXIV's, press C)
-- Gear grid with item icons, job and levels, stats and all job levels.
-- FFXI doesn't let addons draw the 3D character model, so the middle shows your info instead.
C.CHAR_LEFT  = {{'main', 'Main'}, {'range', 'Ranged'}, {'head', 'Head'}, {'body', 'Body'},
                {'hands', 'Hands'}, {'waist', 'Waist'}, {'legs', 'Legs'}, {'feet', 'Feet'}}
C.CHAR_RIGHT = {{'sub', 'Sub'}, {'ammo', 'Ammo'}, {'neck', 'Neck'}, {'left_ear', 'Ear 1'},
                {'right_ear', 'Ear 2'}, {'left_ring', 'Ring 1'}, {'right_ring', 'Ring 2'}, {'back', 'Back'}}
C.CHAR_TABS = {'Gear', 'Stats', 'Jobs', 'Sets'}
C.JOB_ORDER = {'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
               'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN'}
G.char = {open = false, tab = 'Gear', slots = {}, stats = nil, tabs = {}}

-- character stats packet (0x061): base and gear-added stats, attack, defense, resistances
function G.char_stats(data)
    local ok, p = pcall(packets.parse, 'incoming', data)
    if not ok or not p then return end
    local function f(name) return p[name] end
    local st = {base = {}, added = {}, res = {}}
    for _, s in ipairs({'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR'}) do
        st.base[s] = f('Base ' .. s)
        st.added[s] = f('Added ' .. s)
    end
    st.attack, st.defense = f('Attack'), f('Defense')
    for _, e in ipairs({'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark'}) do
        st.res[e] = f(e .. ' Resistance')
    end
    st.master = f('Master Level')
    G.char.stats = st
end

-- what you're wearing: {slot key = {id, name, bag}}
function G.char_gear()
    local eq = windower.ffxi.get_items('equipment') or {}
    local out = {}
    for _, list in ipairs({C.CHAR_LEFT, C.CHAR_RIGHT}) do
        for _, s in ipairs(list) do
            local idx, bag = eq[s[1]], eq[s[1] .. '_bag']
            if idx and idx > 0 and bag then
                local it = windower.ffxi.get_items(bag, idx)
                if it and it.id and it.id > 0 then
                    local r = res.items[it.id]
                    local b = res.bags[bag]
                    out[s[1]] = {id = it.id, name = r and r.en or ('Item ' .. it.id),
                                 long = r and r.enl or nil, bag = b and b.en or ''}
                end
            end
        end
    end
    return out
end

function G.char_create()
    local v = G.char
    v.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                          texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    v.title = ffxi_title('Character')
    v.close = ffxi_button(new_box(' X ', 4))
    v.close:bold(true)
    for i, t in ipairs(C.CHAR_TABS) do v.tabs[i] = ffxi_button(new_box(t, 4)) end
    for _, list in ipairs({C.CHAR_LEFT, C.CHAR_RIGHT}) do
        for _, s in ipairs(list) do
            local sl = {}
            sl.bg = images.new({pos = {x = 0, y = 0}, size = {width = 40, height = 40},
                                texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
            sl.bg:color(14, 22, 52) sl.bg:alpha(230)
            sl.frame = images.new({pos = {x = 0, y = 0}, size = {width = 42, height = 42},
                                   texture = {path = C.ICON_DIR .. 'frame_buff.png', fit = false}, draggable = false})
            sl.frame:alpha(110)
            sl.icon = images.new({pos = {x = 0, y = 0}, size = {width = 34, height = 34},
                                  texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
            sl.label = new_box(s[2], 0)
            sl.label:bg_alpha(0) sl.label:size(7) sl.label:color(120, 130, 165)
            v.slots[s[1]] = sl
        end
    end
    local function emblem(size)
        local e = {}
        e.bg = images.new({pos = {x = 0, y = 0}, size = {width = size, height = size},
                           texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        e.icon = images.new({pos = {x = 0, y = 0}, size = {width = size, height = size},
                             texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        e.frame = images.new({pos = {x = 0, y = 0}, size = {width = size, height = size},
                              texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        e.size = size
        return e
    end
    v.emain = emblem(52)
    v.esub = emblem(30)
    v.center = ffxi_text(new_box('', 2))
    v.center:bg_alpha(0)
    v.body = ffxi_text(new_box('', 4))
    v.body:bg_alpha(0)
    v.gs_save = ffxi_button(new_box(' Save what I wear ', 4))
    v.gs_rows = {}
    for i = 1, C.GS_ROWS do v.gs_rows[i] = ffxi_button(new_box('', 4)) end
end

function G.char_show(on)
    local v = G.char
    local all = {v.panel, v.title, v.close, v.center, v.body}
    for _, b in ipairs(v.tabs) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
    for _, sl in pairs(v.slots) do
        if not on then sl.bg:hide() sl.frame:hide() sl.icon:hide() sl.label:hide() end
    end
    if not on then G.char_emblem(v.emain) G.char_emblem(v.esub) G.gs_hide() end
end

-- job emblem from XivParty's icons; hidden when XivParty isn't installed
function G.char_emblem(e, job, x, y)
    local icon = job and C.xivp_icon('jobIcons', job:lower())
    if not icon then e.bg:hide() e.icon:hide() e.frame:hide() return false end
    local bg, fr = C.xivp_icon('jobIcons', 'bg'), C.xivp_icon('jobIcons', 'frame')
    for _, part in ipairs({{e.bg, bg}, {e.icon, icon}, {e.frame, fr}}) do
        if part[2] then
            part[1]:path(part[2]) part[1]:size(e.size, e.size) part[1]:pos(x, y) part[1]:show()
        else
            part[1]:hide()
        end
    end
    return true
end

function G.job_name(abbr)
    local ok, j = pcall(function() return abbr and res.jobs:with('ens', abbr) end)
    if not ok then j = nil end
    return j and j.en or (abbr or '?')
end

function G.char_draw()
    local v = G.char
    if not v.open then return end
    local p = windower.ffxi.get_player()
    if not p then return end
    local x, y = settings.charwin.x, settings.charwin.y
    v.panel:pos(x - 10, y - 10)
    v.title:text(p.name or 'Character')
    v.title:pos(x - 4, y - 6)
    v.close:pos(x + 352, y - 5)
    local cx = x
    for i, t in ipairs(C.CHAR_TABS) do
        v.tabs[i]:pos(cx, y + 30)
        ffxi_tab(v.tabs[i], t == v.tab)
        cx = cx + #t * 7 + 24
    end

    local gear_tab = v.tab == 'Gear'
    if v.tab ~= 'Sets' then G.gs_hide() end
    -- gear grid: two columns of 8, info in the middle
    local gear = gear_tab and G.char_gear() or {}
    v.gear = gear
    for col, list in ipairs({C.CHAR_LEFT, C.CHAR_RIGHT}) do
        for i, s in ipairs(list) do
            local sl = v.slots[s[1]]
            local sx = (col == 1) and x or (x + 336)
            local sy = y + 64 + (i - 1) * 46
            if gear_tab then
                sl.bg:pos(sx, sy) sl.bg:show()
                sl.frame:pos(sx - 1, sy - 1) sl.frame:show()
                local g = gear[s[1]]
                local path = g and game_icon('item', g.id)
                if g then
                    sl.icon:path(path or (C.ICON_DIR .. 'gear.png'))
                    sl.icon:pos(sx + 3, sy + 3) sl.icon:show()
                    sl.label:hide()
                else
                    sl.icon:hide()
                    sl.label:pos(sx + 3, sy + 14) sl.label:show()
                end
            else
                sl.bg:hide() sl.frame:hide() sl.icon:hide() sl.label:hide()
            end
        end
    end

    local vit = p.vitals or {}
    local head = string.format('%s %d', G.job_name(p.main_job), p.main_job_level or 0)
    if p.sub_job then head = head .. string.format(' / %s %d', G.job_name(p.sub_job), p.sub_job_level or 0) end
    local st = v.stats

    if gear_tab then
        local L = {}
        L[#L + 1] = (p.main_job or '?') .. ' ' .. (p.main_job_level or 0)
        if p.sub_job then L[#L + 1] = (p.sub_job or '') .. ' ' .. (p.sub_job_level or 0) end
        L[#L + 1] = ''
        if p.item_level and p.item_level > 0 then L[#L + 1] = 'Item Lv ' .. p.item_level end
        if st and st.master and st.master > 0 then L[#L + 1] = 'Master Lv ' .. st.master end
        L[#L + 1] = ''
        L[#L + 1] = string.format('HP %d/%d', vit.hp or 0, vit.max_hp or 0)
        L[#L + 1] = string.format('MP %d/%d', vit.mp or 0, vit.max_mp or 0)
        L[#L + 1] = string.format('TP %d', vit.tp or 0)
        if st and st.attack then
            L[#L + 1] = ''
            L[#L + 1] = 'Attack  ' .. st.attack
            L[#L + 1] = 'Defense ' .. (st.defense or 0)
        end
        local n = 0
        for _ in pairs(gear) do n = n + 1 end
        L[#L + 1] = ''
        L[#L + 1] = n .. '/16 slots'
        local has = G.char_emblem(v.emain, p.main_job, x + 150, y + 64)
        G.char_emblem(v.esub, p.sub_job, x + 206, y + 86)
        v.center:text(table.concat(L, '\n'))
        v.center:size(12)
        v.center:pos(x + 92, has and (y + 126) or (y + 70))
        v.center:show()
        v.body:text(head)
        v.body:pos(x, y + 436)
        v.body:show()
    elseif v.tab == 'Sets' then
        v.center:hide()
        G.char_emblem(v.emain) G.char_emblem(v.esub)
        G.gs_draw(x, y)
    else
        v.center:hide()
        G.char_emblem(v.emain, p.main_job, x + 286, y + 60)
        G.char_emblem(v.esub, p.sub_job, x + 342, y + 82)
        local L = {head, ''}
        if v.tab == 'Stats' then
            L[#L + 1] = string.format('HP %d/%d   MP %d/%d   TP %d', vit.hp or 0, vit.max_hp or 0,
                                      vit.mp or 0, vit.max_mp or 0, vit.tp or 0)
            if st then
                L[#L + 1] = ''
                for _, s in ipairs({'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR'}) do
                    local b, a = st.base[s] or 0, st.added[s] or 0
                    L[#L + 1] = string.format('%-4s %4d  %s', s, b + a, a ~= 0 and string.format('(%d %+d)', b, a) or '')
                end
                L[#L + 1] = ''
                L[#L + 1] = string.format('Attack %-6s Defense %s', tostring(st.attack or '?'), tostring(st.defense or '?'))
                L[#L + 1] = ''
                L[#L + 1] = 'Resistances'
                local r = st.res
                L[#L + 1] = string.format('Fire %-5s Ice %-5s Wind %-5s Earth %s',
                    tostring(r.Fire or '?'), tostring(r.Ice or '?'), tostring(r.Wind or '?'), tostring(r.Earth or '?'))
                L[#L + 1] = string.format('Thdr %-5s Water %-3s Light %-4s Dark %s',
                    tostring(r.Lightning or '?'), tostring(r.Water or '?'), tostring(r.Light or '?'), tostring(r.Dark or '?'))
            else
                L[#L + 1] = ''
                L[#L + 1] = 'Stats show after your next zone'
                L[#L + 1] = 'or job change.'
            end
        else
            -- every job's level, two columns
            local jobs = p.jobs or {}
            local col = {}
            for _, j in ipairs(C.JOB_ORDER) do
                local lv = jobs[j] or 0
                local mark = (j == p.main_job) and '>' or (j == p.sub_job and '+' or ' ')
                col[#col + 1] = string.format('%s%-12s %3s', mark, G.job_name(j):sub(1, 12), lv > 0 and tostring(lv) or '-')
            end
            for i = 1, 11 do L[#L + 1] = (col[i] or '') .. '   ' .. (col[i + 11] or '') end
            L[#L + 1] = ''
            L[#L + 1] = '> main job   + support job'
        end
        v.body:text(table.concat(L, '\n'))
        v.body:pos(x, y + 64)
        v.body:show()
    end
end

function G.char_open(on)
    local v = G.char
    v.open = on
    if on then
        if not v.stats and windower.packets and windower.packets.last_incoming then
            local last = windower.packets.last_incoming(0x061)
            if last then G.char_stats(last) end
        end
        G.char_show(true)
        G.char_draw()
        if LAYER.raise then LAYER.raise('char') end
    else
        G.char_show(false)
    end
end

-- hover a gear slot: item name, bag and description
function G.char_tip(x, y)
    local v = G.char
    if not v.open or v.tab ~= 'Gear' or not v.gear then return nil end
    for key, sl in pairs(v.slots) do
        if sl.bg:hover(x, y) then
            local g = v.gear[key]
            if not g then return nil end
            local text = g.name .. (g.bag ~= '' and ('  (' .. g.bag .. ')') or '')
            local d = res.item_descriptions and res.item_descriptions[g.id]
            if d and d.en then text = text .. '\n' .. d.en end
            return text
        end
    end
end

function G.char_mouse(type, x, y, delta)
    local v = G.char
    if not v.open then return false end
    if type ~= 1 and type ~= 4 then return false end
    if v.close:hover(x, y) then G.char_open(false) return true end
    for i, t in ipairs(C.CHAR_TABS) do
        if v.tabs[i]:hover(x, y) then v.tab = t G.char_draw() return true end
    end
    if G.gs_mouse(type, x, y) then return true end
    return v.panel:hover(x, y)
end

---------------------------------------------------------------- mount guide (like FFXIV's)
-- Lists the mounts you own (from your key items). Click to ride, drag onto a hotbar slot.
C.MOUNT_ROWS = 14
G.mnt = {open = false, list = {}, scroll = 0, rows = {}, icons = {}}

-- your mounts: key items in the Mounts group, "♪Raptor companion" -> "Raptor"
function G.mnt_build()
    local out, seen = {}, {}
    -- mount names the game knows: "raptor" -> "Raptor"
    local known = {}
    for _, m in pairs(res.mounts or {}) do if type(m) == 'table' and m.en then known[m.en:lower()] = m.en end end
    for _, id in pairs(windower.ffxi.get_key_items() or {}) do
        local ki = res.key_items[id]
        local en = ki and ki.en
        if en then
            local base = en:gsub('\226\153\170', ''):gsub('^[^%w]+', ''):gsub('%s+[Cc]ompanion$', '')
            local name = known[base:lower()]
            if not name and (ki.category == 'Mounts' or en:lower():find('companion$')) then name = base end
            if en:lower() == 'chocobo license' then name = known['chocobo'] or 'Chocobo' end
            if name and name ~= '' and not name:lower():find('whistle') and not seen[name:lower()] then
                seen[name:lower()] = true
                out[#out + 1] = name
            end
        end
    end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    G.mnt.mine = {}
    for _, n in ipairs(out) do G.mnt.mine[n:lower()] = true end
    G.mnt.owned = #out
    if G.mnt.all then
        -- collection view: every mount in the game, yours first-class, the rest grayed out
        local all, got = {}, {}
        for _, m in pairs(res.mounts or {}) do
            if type(m) == 'table' and m.en and m.en ~= '' and not got[m.en:lower()] then
                got[m.en:lower()] = true
                all[#all + 1] = m.en
            end
        end
        for _, n in ipairs(out) do if not got[n:lower()] then all[#all + 1] = n end end
        table.sort(all, function(a, b) return a:lower() < b:lower() end)
        out = all
    end
    G.mnt.list = out
end

function G.mnt_cmd(name) return '/mount "' .. name .. '"' end

function G.mnt_ride(name)
    if not name then
        local l = G.mnt.list
        if #l == 0 then msg('No mounts found.') return end
        name = l[math.random(#l)]
    end
    windower.send_command('input ' .. G.mnt_cmd(name))
end

function G.mnt_create()
    local v = G.mnt
    v.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                          texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    v.title = ffxi_title('Mounts')
    v.close = ffxi_button(new_box(' X ', 4))
    v.close:bold(true)
    v.random = ffxi_button(new_box(' Random ', 4))
    v.dismount = ffxi_button(new_box(' Dismount ', 4))
    v.allbtn = ffxi_button(new_box(' All mounts ', 4))
    for i = 1, C.MOUNT_ROWS do
        v.rows[i] = ffxi_text(new_box('', 6))
        local mi = windower.file_exists(C.ICON_DIR .. 'custom/mount.png') and (C.ICON_DIR .. 'custom/mount.png')
                   or (C.ICON_DIR .. 'mount.png')
        v.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 24, height = 24},
                                 texture = {path = mi, fit = false}, draggable = false})
    end
    v.up   = ffxi_button(new_box(' Up ', 4))
    v.down = ffxi_button(new_box(' Down ', 4))
    v.info = ffxi_text(new_box('', 4))
end

function G.mnt_show(on)
    local v = G.mnt
    local all = {v.panel, v.title, v.close, v.random, v.dismount, v.allbtn, v.up, v.down, v.info}
    for _, b in ipairs(v.rows) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
    if not on then for _, b in ipairs(v.icons) do b:hide() end end
end

function G.mnt_draw()
    local v = G.mnt
    if not v.open then return end
    local x, y = settings.mountwin.x, settings.mountwin.y
    v.panel:pos(x - 10, y - 10)
    v.title:pos(x - 4, y - 6)
    v.close:pos(x + 352, y - 5)
    v.random:pos(x, y + 30)
    v.dismount:pos(x + 84, y + 30)
    v.allbtn:text(v.all and ' My mounts ' or ' All mounts ')
    v.allbtn:pos(x + 186, y + 30)
    local max_scroll = math.max(0, #v.list - C.MOUNT_ROWS)
    v.scroll = math.max(0, math.min(v.scroll, max_scroll))
    for r = 1, C.MOUNT_ROWS do
        local name = v.list[v.scroll + r]
        local ry = y + 62 + (r - 1) * 26
        if name then
            local have = not v.all or (v.mine and v.mine[name:lower()])
            v.rows[r]:text(string.format('%-38s', name .. (have and '' or '  (not yet)')))
            if have then v.rows[r]:color(255, 255, 255) else v.rows[r]:color(130, 130, 130) end
            -- icons/custom/<Mount>.png if you have one, else the general mount icon
            local own = custom_icon(name)
            local def = windower.file_exists(C.ICON_DIR .. 'custom/mount.png') and (C.ICON_DIR .. 'custom/mount.png')
                        or (C.ICON_DIR .. 'mount.png')
            v.icons[r]:path(own or def)
            v.icons[r]:pos(x, ry) v.icons[r]:alpha(have and 255 or 70) v.icons[r]:show()
        else
            v.rows[r]:text(string.format('%-38s', ''))
            v.icons[r]:hide()
        end
        v.rows[r]:pos(x + 30, ry)
    end
    local by = y + 62 + C.MOUNT_ROWS * 26 + 6
    v.up:pos(x, by)
    v.down:pos(x + 50, by)
    local p = windower.ffxi.get_player()
    local riding = p and p.status == 85
    local count = v.all and string.format('%d of %d mounts', v.owned or 0, #v.list) or string.format('%d mounts', #v.list)
    v.info:text(string.format('%s%s\nClick to ride. Drag any of these, or Random, to a hotbar.', count, riding and '  (riding)' or ''))
    v.info:pos(x, by + 26)
end

function G.mnt_open(on)
    local v = G.mnt
    v.open = on
    if on then
        G.mnt_build()
        v.scroll = 0
        G.mnt_show(true)
        G.mnt_draw()
        if LAYER.raise then LAYER.raise('mount') end
    else
        G.mnt_show(false)
    end
end

function G.mnt_mouse(type, x, y, delta)
    local v = G.mnt
    if not v.open then return false end
    if type == 10 then
        if v.panel:hover(x, y) then v.scroll = v.scroll + (delta > 0 and -3 or 3) G.mnt_draw() return true end
        return false
    end
    if type ~= 1 and type ~= 4 then return false end
    if v.close:hover(x, y) then G.mnt_open(false) return true end
    -- Random and Dismount: click to use, or drag onto a hotbar slot
    if type == 1 and v.random:hover(x, y) then
        G.inv.press = {e = {name = 'Mount Roulette'}, x = x, y = y, moved = false,
                       slot = {label = 'Roulette', cmd = '//hy mount random'},
                       click = function() G.mnt_build() G.mnt_ride(nil) end}
        return true
    end
    if type == 1 and v.dismount:hover(x, y) then
        G.inv.press = {e = {name = 'Dismount'}, x = x, y = y, moved = false,
                       slot = {label = 'Dismount', cmd = '/dismount'},
                       click = function() windower.send_command('input /dismount') end}
        return true
    end
    if v.up:hover(x, y) then v.scroll = v.scroll - C.MOUNT_ROWS G.mnt_draw() return true end
    if v.down:hover(x, y) then v.scroll = v.scroll + C.MOUNT_ROWS G.mnt_draw() return true end
    if v.allbtn:hover(x, y) then v.all = not v.all v.scroll = 0 G.mnt_build() G.mnt_draw() return true end
    for r = 1, C.MOUNT_ROWS do
        local name = v.list[v.scroll + r]
        if name and v.all and not (v.mine and v.mine[name:lower()]) and (v.rows[r]:hover(x, y) or v.icons[r]:hover(x, y)) then
            return true      -- not unlocked yet: nothing to ride
        end
        if name and (v.rows[r]:hover(x, y) or v.icons[r]:hover(x, y)) then
            if type == 1 then
                -- press: drag to a hotbar, or a plain click rides (handled on release)
                G.inv.press = {e = {name = name}, x = x, y = y, moved = false,
                               slot = {label = make_label(name), cmd = G.mnt_cmd(name)},
                               click = function() G.mnt_ride(name) end}
            end
            return true
        end
    end
    return v.panel:hover(x, y)
end

---------------------------------------------------------------- journal: story progress, quests and a tracker
-- The game sends your mission and quest log in packet 0x056 when you log in or zone.
-- Names come from data/questdata.lua (built from LandSandBoat's lists).
C.JR_ROWS = 18
C.JR_TABS = {'Story', 'Quests', 'Tracked'}
C.JR_QUEST_PORTS = {[0x50] = 'sandoria', [0x58] = 'bastok', [0x60] = 'windurst', [0x68] = 'jeuno',
                    [0x70] = 'other_areas', [0x78] = 'outlands', [0x80] = 'aht_urhgan', [0x88] = 'crystal_war',
                    [0xE0] = 'abyssea', [0xF0] = 'adoulin', [0x100] = 'coalition'}
C.JR_DONE_PORTS  = {[0x90] = 'sandoria', [0x98] = 'bastok', [0xA0] = 'windurst', [0xA8] = 'jeuno',
                    [0xB0] = 'other_areas', [0xB8] = 'outlands', [0xC0] = 'aht_urhgan', [0xC8] = 'crystal_war',
                    [0xE8] = 'abyssea', [0xF8] = 'adoulin', [0x108] = 'coalition'}
C.JR_AREA_NAME = {sandoria = "San d'Oria", bastok = 'Bastok', windurst = 'Windurst', jeuno = 'Jeuno',
                  other_areas = 'Other Areas', outlands = 'Outlands', aht_urhgan = 'Aht Urhgan',
                  crystal_war = 'Crystal War', abyssea = 'Abyssea', adoulin = 'Adoulin', coalition = 'Coalition'}
C.JR_AREA_ORDER = {'sandoria', 'bastok', 'windurst', 'jeuno', 'other_areas', 'outlands', 'aht_urhgan',
                   'crystal_war', 'abyssea', 'adoulin', 'coalition'}
C.JR_NATIONS = {[0] = {"San d'Oria", 'sandoria'}, [1] = {'Bastok', 'bastok'}, [2] = {'Windurst', 'windurst'}}
G.jr = {open = false, tab = 'Story', scroll = 0, rows = {}, tabs = {}, story = {}, cur = {}, done = {},
        tracked = {}, names = nil, sel = nil, lines = {}, trk = {}}

function G.jr_names()
    if G.jr.names == nil then
        local fn = loadfile(C.DATA .. 'questdata.lua')
        local ok, t = false, nil
        if fn then ok, t = pcall(fn) end
        G.jr.names = (ok and type(t) == 'table') and t or false
    end
    return G.jr.names or {missions = {}, quests = {}}
end

function G.jr_mission(line, id)
    if not id or id == 65535 or id == 0xFFFFFFFF then return nil end
    local t = G.jr_names().missions[line] or {}
    return t[id] or ('Mission #' .. id)
end

-- where a quest starts / where a mission begins: "Deraquien, Southern San d'Oria"
function G.jr_where(kind, key, id)
    local t = G.jr_names()[kind] or {}
    local e = (t[key] or {})[id]
    if not e then return nil end
    return e.npc and (e.npc .. ', ' .. e.zone) or e.zone
end

function G.jr_quest(area, id)
    local t = G.jr_names().quests[area] or {}
    return t[id] or ('Quest #' .. id)
end

-- bits set in 8 words -> {[id] = true}
function G.jr_bits(w, words)
    local set = {}
    for i = 0, words - 1 do
        local v = w[i] or 0
        if v ~= 0 then
            for b = 0, 31 do
                if bit.band(v, bit.lshift(1, b)) ~= 0 then set[i * 32 + b] = true end
            end
        end
    end
    return set
end

function G.jr_packet(data)
    if #data < 0x26 then return end
    local port = data:unpack('H', 0x25)
    local w = {}
    for i = 0, 7 do w[i] = data:unpack('I', 5 + 4 * i) end
    local s = G.jr.story
    if port == 0xFFFF then
        s.nation, s.nation_mission, s.zilart, s.cop = w[0], w[1], w[2], w[3]
        local add = data:unpack('H', 25)
        s.acp = bit.band(add, 0xF)
        s.amk = bit.band(bit.rshift(add, 4), 0xF)
        s.asa = bit.band(bit.rshift(add, 8), 0xF)
        local soa, rov = data:unpack('I', 29), data:unpack('I', 33)
        s.soa = soa >= 0x6E and math.floor((soa - 0x6E) / 2) or nil
        s.rov = rov >= 0x6C and (rov - 0x6C) or nil
        s.got = true
    elseif C.JR_QUEST_PORTS[port] then
        local area = C.JR_QUEST_PORTS[port]
        if area == 'aht_urhgan' then
            G.jr.cur[area] = G.jr_bits(w, 4)
            s.toau, s.wotg = w[5], w[6]
        else
            G.jr.cur[area] = G.jr_bits(w, 8)
        end
    elseif C.JR_DONE_PORTS[port] then
        G.jr.done[C.JR_DONE_PORTS[port]] = G.jr_bits(w, 8)
    else
        return
    end
    G.jr_trk_draw()
    if G.jr.open then G.jr_draw() end
end

---------------------------------------------------------------- tracked list (saved per character)
function G.jr_file()
    local p = windower.ffxi.get_player()
    return p and (C.DATA .. 'tracked_' .. p.name .. '.lua') or nil
end

function G.jr_load()
    G.jr.tracked = {}
    local f = G.jr_file()
    if f and windower.file_exists(f) then
        local fn = loadfile(f)
        local ok, t = false, nil
        if fn then ok, t = pcall(fn) end
        if ok and type(t) == 'table' then G.jr.tracked = t end
    end
end

function G.jr_save()
    local f = G.jr_file()
    if not f then return end
    local L = {'-- Hydaelyn tracked quests', 'return {'}
    for _, e in ipairs(G.jr.tracked) do
        L[#L + 1] = string.format('    {name = %q, note = %q, area = %s, id = %s, line = %s, mid = %s, where = %s},',
            e.name or '', e.note or '',
            e.area and string.format('%q', e.area) or 'nil', e.id and tostring(e.id) or 'nil',
            e.line and string.format('%q', e.line) or 'nil', e.mid and tostring(e.mid) or 'nil',
            e.where and string.format('%q', e.where) or 'nil')
    end
    L[#L + 1] = '}'
    local fh = io.open(f, 'w')
    if fh then fh:write(table.concat(L, '\n') .. '\n') fh:close() end
end

function G.jr_is_tracked(area, id)
    for i, e in ipairs(G.jr.tracked) do if e.area == area and e.id == id then return i end end
end

function G.jr_toggle(area, id)
    local i = G.jr_is_tracked(area, id)
    if i then table.remove(G.jr.tracked, i)
    else G.jr.tracked[#G.jr.tracked + 1] = {name = G.jr_quest(area, id), note = '', area = area, id = id,
                                            where = G.jr_where('quest_info', area, id)} end
    G.jr_save()
    G.jr_trk_draw()
end

-- the story's current mission id for a storyline ('sandoria', 'cop', ...)
function G.jr_story_cur(line)
    local s = G.jr.story
    if not s.got then return nil end
    if line == 'sandoria' or line == 'bastok' or line == 'windurst' then return s.nation_mission end
    return s[line]
end

function G.jr_done_entry(e)
    if e.line and e.mid then
        -- a tracked mission is done once the story has moved past it
        local cur = G.jr_story_cur(e.line)
        return cur ~= nil and cur ~= e.mid
    end
    return e.area and e.id and G.jr.done[e.area] and G.jr.done[e.area][e.id]
        and not (G.jr.cur[e.area] and G.jr.cur[e.area][e.id])
end

function G.jr_mission_tracked(line, mid)
    for i, e in ipairs(G.jr.tracked) do if e.line == line and e.mid == mid then return i end end
end

function G.jr_toggle_mission(line, mid)
    local i = G.jr_mission_tracked(line, mid)
    if i then table.remove(G.jr.tracked, i)
    else G.jr.tracked[#G.jr.tracked + 1] = {name = G.jr_mission(line, mid), note = '', line = line, mid = mid,
                                            where = G.jr_where('mission_info', line, mid)} end
    G.jr_save()
    G.jr_trk_draw()
end

---------------------------------------------------------------- the window
function G.jr_create()
    local v = G.jr
    v.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                          texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    v.title = ffxi_title('Journal')
    v.close = ffxi_button(new_box(' X ', 4))
    v.close:bold(true)
    for i, t in ipairs(C.JR_TABS) do v.tabs[i] = ffxi_button(new_box(t, 4)) end
    for i = 1, C.JR_ROWS do v.rows[i] = ffxi_text(new_box('', 2)) end
    v.up   = ffxi_button(new_box(' Up ', 4))
    v.down = ffxi_button(new_box(' Down ', 4))
    v.info = ffxi_text(new_box('', 4))
end

function G.jr_show(on)
    local v = G.jr
    local all = {v.panel, v.title, v.close, v.up, v.down, v.info}
    for _, b in ipairs(v.tabs) do all[#all + 1] = b end
    for _, b in ipairs(v.rows) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
end

-- the lines for the current tab: {text, area, id, header, ti}
function G.jr_build_lines()
    local v, L, s = G.jr, {}, G.jr.story
    if v.tab == 'Story' then
        if not s.got then
            L[#L + 1] = {text = 'Zone once (or log in again) so the game'}
            L[#L + 1] = {text = 'sends your mission log.'}
        else
            local function row(label, line, id)
                local name = G.jr_mission(line, id)
                L[#L + 1] = {text = label, header = true}
                local mark = (name and G.jr_mission_tracked(line, id)) and '* ' or '  '
                L[#L + 1] = {text = mark .. (name or 'Not started or finished'), mline = name and line, mid = name and id}
                local where = name and G.jr_where('mission_info', line, id)
                if where then L[#L + 1] = {text = '    Starts at: ' .. where, note = true, loc = G.jr_loc('mission_info', line, id)} end
            end
            local nat = C.JR_NATIONS[s.nation]
            if nat then row(nat[1] .. ' (nation)', nat[2], s.nation_mission) end
            row('Rise of the Zilart', 'zilart', s.zilart)
            row('Chains of Promathia', 'cop', s.cop)
            if s.toau then row('Treasures of Aht Urhgan', 'toau', s.toau) end
            if s.wotg then row('Wings of the Goddess', 'wotg', s.wotg) end
            row('A Crystalline Prophecy', 'acp', s.acp)
            row("A Moogle Kupo d'Etat", 'amk', s.amk)
            row('A Shantotto Ascension', 'asa', s.asa)
            row('Seekers of Adoulin', 'soa', s.soa)
            row("Rhapsodies of Vana'diel", 'rov', s.rov)
        end
    elseif v.tab == 'Quests' then
        local any = false
        for _, area in ipairs(C.JR_AREA_ORDER) do
            local set = v.cur[area]
            if set then
                local ids = {}
                for id in pairs(set) do ids[#ids + 1] = id end
                table.sort(ids)
                if #ids > 0 then
                    any = true
                    local closed = settings.jr_closed and settings.jr_closed[area]
                    L[#L + 1] = {text = (closed and '+ ' or '- ') .. C.JR_AREA_NAME[area] .. ' (' .. #ids .. ')',
                                 header = true, group = area}
                    for _, id in ipairs(closed and {} or ids) do
                        local mark = G.jr_is_tracked(area, id) and '* ' or '  '
                        L[#L + 1] = {text = mark .. G.jr_quest(area, id), area = area, id = id}
                        if v.pick and v.pick.area == area and v.pick.id == id then
                            L[#L + 1] = {text = '    Starts at: ' .. (G.jr_where('quest_info', area, id) or 'unknown'), note = true,
                                         loc = G.jr_loc('quest_info', area, id)}
                        end
                    end
                end
            end
        end
        if not any then
            L[#L + 1] = {text = next(v.cur) and 'No quests in progress.' or 'Zone once so the game sends your quest log.'}
        end
    else
        for i, e in ipairs(v.tracked) do
            local done = G.jr_done_entry(e)
            L[#L + 1] = {text = (done and '[done] ' or '') .. e.name, ti = i}
            if e.where then L[#L + 1] = {text = '    Starts at: ' .. e.where, ti = i, note = true,
                                         loc = (e.area and e.id and G.jr_loc('quest_info', e.area, e.id))
                                            or (e.line and e.mid and G.jr_loc('mission_info', e.line, e.mid))} end
            if e.note and e.note ~= '' then L[#L + 1] = {text = '    ' .. e.note, ti = i, note = true} end
        end
        if #v.tracked == 0 then
            L[#L + 1] = {text = 'Nothing tracked yet.'}
            L[#L + 1] = {text = 'Click a quest on the Quests tab, or'}
            L[#L + 1] = {text = 'type //hy track <anything>.'}
        end
    end
    v.lines = L
end

function G.jr_draw()
    local v = G.jr
    if not v.open then return end
    local x, y = settings.journalwin.x, settings.journalwin.y
    v.panel:pos(x - 10, y - 10)
    v.title:pos(x - 4, y - 6)
    v.close:pos(x + 352, y - 5)
    local cx = x
    for i, t in ipairs(C.JR_TABS) do
        v.tabs[i]:pos(cx, y + 30)
        ffxi_tab(v.tabs[i], t == v.tab)
        cx = cx + #t * 7 + 24
    end
    G.jr_build_lines()
    local max_scroll = math.max(0, #v.lines - C.JR_ROWS)
    v.scroll = math.max(0, math.min(v.scroll, max_scroll))
    for r = 1, C.JR_ROWS do
        local ln = v.lines[v.scroll + r]
        local row = v.rows[r]
        local txt = ln and ln.text or ''
        if ln and ln.loc then txt = txt:sub(1, 38) .. ' [Find]' end
        row:text(string.format('%-46s', txt:sub(1, 46)))
        row:pos(x, y + 62 + (r - 1) * 20)
        if ln and ln.header then row:color(255, 225, 130)
        elseif ln and ln.note then row:color(170, 180, 210)
        elseif ln and ln.ti and v.sel == ln.ti then row:color(130, 200, 255)
        else row:color(235, 238, 248) end
    end
    local by = y + 62 + C.JR_ROWS * 20 + 6
    v.up:pos(x, by)
    v.down:pos(x + 50, by)
    local hint = (v.tab == 'Quests') and 'Click an area to fold it. Click a quest: where it\nstarts, then [Find] for the map. Right-click: track.'
        or (v.tab == 'Tracked') and 'Click to pick. Right-click removes.\n//hy track note <text> adds a note to it.'
        or "Right-click a mission to track it (* = tracked).\n'Starts at' is where it begins, not your next step."
    v.info:text(hint)
    v.info:pos(x, by + 26)
end

function G.jr_open(on)
    local v = G.jr
    v.open = on
    if on then
        v.scroll = 0
        G.jr_show(true)
        G.jr_draw()
        if LAYER.raise then LAYER.raise('journal') end
    else
        G.jr_show(false)
    end
end

function G.jr_mouse(type, x, y, delta)
    local v = G.jr
    if not v.open then return false end
    if type == 10 then
        if v.panel:hover(x, y) then v.scroll = v.scroll + (delta > 0 and -3 or 3) G.jr_draw() return true end
        return false
    end
    if type ~= 1 and type ~= 4 then return false end
    local right = type == 4
    if v.close:hover(x, y) then G.jr_open(false) return true end
    for i, t in ipairs(C.JR_TABS) do
        if v.tabs[i]:hover(x, y) then v.tab, v.scroll = t, 0 G.jr_draw() return true end
    end
    if v.up:hover(x, y) then v.scroll = v.scroll - C.JR_ROWS G.jr_draw() return true end
    if v.down:hover(x, y) then v.scroll = v.scroll + C.JR_ROWS G.jr_draw() return true end
    for r = 1, C.JR_ROWS do
        local ln = v.lines[v.scroll + r]
        if ln and v.rows[r]:hover(x, y) then
            if ln.mline and ln.mid and right then
                G.jr_toggle_mission(ln.mline, ln.mid)          -- right-click a mission: track / untrack
            elseif ln.group then
                -- click an area name to fold it shut or open it
                settings.jr_closed = settings.jr_closed or {}
                settings.jr_closed[ln.group] = not settings.jr_closed[ln.group] or nil
                config.save(settings)
            elseif ln.loc and not right then
                G.rd_set(ln.loc)
            elseif ln.area and ln.id and right then
                G.jr_toggle(ln.area, ln.id)                -- right-click: track / untrack
            elseif ln.area and ln.id then
                local same = v.pick and v.pick.area == ln.area and v.pick.id == ln.id
                v.pick = (not same) and {area = ln.area, id = ln.id} or nil   -- click: show who gives it
            elseif ln.ti then
                if right then
                    table.remove(v.tracked, ln.ti)
                    v.sel = nil
                    G.jr_save() G.jr_trk_draw()
                else
                    v.sel = ln.ti
                end
            end
            G.jr_draw()
            return true
        end
    end
    return v.panel:hover(x, y)
end

---------------------------------------------------------------- on-screen tracker (like FFXIV's duty list)
function G.jr_trk_create()
    local t = G.jr.trk
    t.title = new_box('Tracking', 3)
    t.title:bg_color(C.col('bg')) t.title:bg_alpha(215) t.title:bold(true) t.title:color(255, 225, 130)
    t.body = new_box('', 4)
    t.body:bg_color(C.col('bg')) t.body:bg_alpha(170)
end

function G.jr_trk_draw()
    local t = G.jr.trk
    if not t.title then return end
    local list = G.jr.tracked
    if not visible or not settings.quest_tracker or (#list == 0 and not G.moving) then
        t.title:hide() t.body:hide() return
    end
    local L = {}
    for _, e in ipairs(list) do
        L[#L + 1] = (G.jr_done_entry(e) and '[done] ' or '> ') .. e.name
        if e.note and e.note ~= '' then L[#L + 1] = '    ' .. e.note
        elseif e.where then L[#L + 1] = '    Starts at: ' .. e.where end
    end
    if #L == 0 then L[1] = '(nothing tracked)' end
    local x, y = settings.tracker.x, settings.tracker.y
    t.title:pos(x, y)
    t.body:text(table.concat(L, '\n'))
    t.body:pos(x, y + 22)
    t.title:show() t.body:show()
end

---------------------------------------------------------------- radar: a small north-up map dot for a quest or mission start
-- FFXI doesn't let addons draw its map, so this shows you (center) and the spot (gold) with distance and direction.
G.rd = {target = nil}
C.RD_SIZE = 170

function G.jr_loc(kind, key, id)
    local t = G.jr_names()[kind] or {}
    local e = (t[key] or {})[id]
    if not e or not e.zid then return nil end
    return {zid = e.zid, x = e.x, y = e.y, label = e.npc or e.zone, zone = e.zone}
end

function G.rd_create()
    local r = G.rd
    -- same window frame as the other Hydaelyn windows
    r.panel = images.new({pos = {x = 0, y = 0}, size = {width = 200, height = 200},
                          texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    r.bg = images.new({pos = {x = 0, y = 0}, size = {width = C.RD_SIZE, height = C.RD_SIZE},
                       texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    r.bg:color(C.col('search')) r.bg:alpha(220)
    r.map = images.new({pos = {x = 0, y = 0}, size = {width = C.RD_SIZE, height = C.RD_SIZE},
                        texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
    r.ring = images.new({pos = {x = 0, y = 0}, size = {width = C.RD_SIZE, height = C.RD_SIZE},
                         texture = {path = C.ICON_DIR .. 'frame_radar.png', fit = false}, draggable = false})
    r.ring:alpha(120)
    r.me = images.new({pos = {x = 0, y = 0}, size = {width = 26, height = 26},
                       texture = {path = C.ICON_DIR .. 'me.png', fit = false}, draggable = false})
    r.dot = images.new({pos = {x = 0, y = 0}, size = {width = 22, height = 22},
                        texture = {path = C.ICON_DIR .. 'pin.png', fit = false}, draggable = false})
    r.title = ffxi_text(new_box('Find', 5))
    r.title:bold(true) r.title:color(255, 255, 255)
    r.north = new_box('N', 0)
    r.north:bg_alpha(0) r.north:bold(true) r.north:color(255, 255, 255) r.north:stroke_width(2) r.north:stroke_alpha(255)
    r.info = ffxi_text(new_box('', 4))
    r.close = ffxi_button(new_box(' X ', 4))
    r.close:bold(true)
end

-- the frame, title and X around a box S wide at x0, y0 (title band above, info line below)
function G.rd_frame(x0, y0, S, label)
    local r = G.rd
    r.panel:size(S + 20, S + 80) r.panel:pos(x0 - 10, y0 - 40) r.panel:show()
    local w = math.floor((S - 40) / 7)
    r.title:text(string.format('%-' .. w .. 's', ('Find: ' .. (label or '?')):sub(1, w)))
    r.title:pos(x0 - 4, y0 - 36) r.title:show()
    r.close:pos(x0 + S - 28, y0 - 35) r.close:show()
end

function G.rd_hide()
    local r = G.rd
    if not r.bg then return end
    for _, o in ipairs({r.panel, r.bg, r.map, r.ring, r.me, r.dot, r.title, r.north, r.info, r.close}) do o:hide() end
end

function G.rd_set(loc)
    G.rd.target = loc
    if not loc then G.rd_hide() msg('Find: off') return end
    msg('Find: ' .. (loc.label or '?') .. ', ' .. (loc.zone or ''))
    G.rd_draw()
end

-- map pictures (maps/<zone>_<map>.png) and where each zone sits on them (data/maps.lua)
C.MAP_DIR = windower.addon_path .. 'maps/'
function G.map_cal()
    if G.rd.cal == nil then
        local fn = loadfile(C.DATA .. 'maps.lua')
        local ok, t = false, nil
        if fn then ok, t = pcall(fn) end
        G.rd.cal = (ok and type(t) == 'table') and t or false
    end
    return G.rd.cal or {}
end

-- which map of a zone covers a spot (h = height; nil = ignore height)
function G.map_pick(zid, x, y, h)
    local maps = G.map_cal()[zid]
    if not maps then return nil end
    local first
    for mid, m in pairs(maps) do
        local path = C.MAP_DIR .. zid .. '_' .. mid .. '.png'
        G.rd.has = G.rd.has or {}
        if G.rd.has[path] == nil then G.rd.has[path] = windower.file_exists(path) end
        if G.rd.has[path] then
            first = first or mid
            for _, b in ipairs(m.boxes or {}) do
                local x1, x2 = math.min(b[1], b[4]), math.max(b[1], b[4])
                local h1, h2 = math.min(b[2], b[5]), math.max(b[2], b[5])
                local y1, y2 = math.min(b[3], b[6]), math.max(b[3], b[6])
                if x >= x1 and x <= x2 and y >= y1 and y <= y2 and (h == nil or (h >= h1 and h <= h2)) then
                    return mid, m
                end
            end
        end
    end
    if first then return first, maps[first] end
end

-- point your marker the way you're facing (32 pictures in icons/me/, 0 = east, turning clockwise)
function G.rd_face(img)
    local me = windower.ffxi.get_mob_by_target('me')
    if not me or not me.facing then img:path(C.ICON_DIR .. 'me.png') return end
    local a = me.facing
    if settings.facing_flip then a = -a end
    local i = math.floor((a % (2 * math.pi)) / (2 * math.pi) * 32 + 0.5) % 32
    local path = string.format('%sme/me_%02d.png', C.ICON_DIR, i)
    if G.rd.face_path ~= path then G.rd.face_path = path img:path(path) end
end

-- world spot -> pixel on a map shown S wide
function G.map_px(m, x, y, S)
    local k = 2 * S / 512
    return (m[2] + m[1] * x) * k, (m[4] + m[3] * y) * k
end

C.RD_DIRS = {'N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'}
function G.rd_draw()
    local r, t = G.rd, G.rd.target
    if not r.bg then return end
    if not t or not visible then G.rd_hide() return end
    if G.rd_draw_map() then return end
    r.map:hide()
    r.bg:size(C.RD_SIZE, C.RD_SIZE) r.ring:size(C.RD_SIZE, C.RD_SIZE)
    local x0, y0 = settings.radar.x, settings.radar.y
    local S = C.RD_SIZE
    G.rd_frame(x0, y0, S, t.label)
    r.bg:pos(x0, y0) r.bg:show()
    r.ring:pos(x0, y0) r.ring:show()
    r.north:pos(x0 + S / 2 - 4, y0 + 2) r.north:show()
    local cx, cy = x0 + S / 2, y0 + S / 2
    G.rd_face(r.me)
    r.me:pos(cx - 13, cy - 13) r.me:show()
    local info = windower.ffxi.get_info()
    local me = windower.ffxi.get_mob_by_target('me')
    local here = info and info.zone == t.zid and not info.mog_house
    if not here or not me or not t.x then
        r.dot:hide()
        local zname = (res.zones[t.zid] and res.zones[t.zid].en) or t.zone or '?'
        r.info:text(here and 'In this zone (no exact spot known)' or ('Go to ' .. zname))
        r.info:pos(x0, y0 + S + 6) r.info:show()
        return
    end
    local dx, dy = t.x - me.x, t.y - me.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local range = math.max(40, math.min(dist * 1.3, 300))       -- zoom so the spot fits
    local scale = (S / 2 - 10) / range
    local sx, sy = dx * scale, -dy * scale
    local len = math.sqrt(sx * sx + sy * sy)
    local edge = S / 2 - 10
    if len > edge then sx, sy = sx * edge / len, sy * edge / len end
    r.dot:pos(cx + sx - 11, cy + sy - 11) r.dot:show()
    local ang = (math.deg(math.atan2(dx, dy)) + 360) % 360
    local dir = C.RD_DIRS[math.floor((ang + 22.5) / 45) % 8 + 1]
    if dist < 6 then
        r.info:text("You're here")
    else
        r.info:text(string.format('%d yalms %s', math.floor(dist + 0.5), dir))
    end
    r.info:pos(x0, y0 + S + 6) r.info:show()
end

-- Find box with the real map picture. Returns false when there's no picture, so the plain radar shows.
function G.rd_draw_map()
    local r, t = G.rd, G.rd.target
    -- "My map": follow whatever zone you're in, no pin
    if t.me_only then
        local inf = windower.ffxi.get_info()
        if inf and inf.zone ~= t.zid then
            t.zid = inf.zone
            t.label = (res.zones[t.zid] and res.zones[t.zid].en) or 'My map'
        end
    end
    if not t.zid then return false end
    local info = windower.ffxi.get_info()
    local me = windower.ffxi.get_mob_by_target('me')
    local inside = info and info.mog_house       -- the Mog House has its own coordinates
    local here = info and info.zone == t.zid and me and not inside
    -- in the target's zone: the floor you're on; elsewhere: the target's floor
    local mid, m
    if here then mid, m = G.map_pick(t.zid, me.x, me.y, me.z)
    else mid, m = G.map_pick(t.zid, t.x or 0, t.y or 0, nil) end
    if not mid then return false end
    local S = tonumber(settings.map_size) or 300
    local x0, y0 = settings.radar.x, settings.radar.y
    G.rd_frame(x0, y0, S, t.label)
    r.bg:hide()
    r.map:path(C.MAP_DIR .. t.zid .. '_' .. mid .. '.png')
    r.map:size(S, S) r.map:pos(x0, y0) r.map:show()
    r.ring:size(S, S) r.ring:pos(x0, y0) r.ring:show()
    r.north:hide()
    local function place(img, wx, wy, half)
        local px, py = G.map_px(m, wx, wy, S)
        px = math.max(0, math.min(S, px)) py = math.max(0, math.min(S, py))
        img:pos(x0 + px - half, y0 + py - half) img:show()
    end
    -- the red pin pulses a little so it stands out on the map
    r.dot:alpha(math.floor(180 + 75 * math.sin(os.clock() * 6)))
    local zname = (res.zones[t.zid] and res.zones[t.zid].en) or t.zone or '?'
    if t.me_only then
        r.dot:hide()
        if me and not inside then G.rd_face(r.me) place(r.me, me.x, me.y, 13) else r.me:hide() end
        r.info:text((t.label or '') .. (inside and '  (in your Mog House)' or ''))
        r.info:pos(x0, y0 + S + 6) r.info:show()
        return true
    end
    if not t.x then
        r.dot:hide()
        if here then G.rd_face(r.me) place(r.me, me.x, me.y, 13) else r.me:hide() end
        r.info:text(here and 'Somewhere in this zone (exact spot unknown)' or ('Go to ' .. zname .. ' (exact spot unknown)'))
        r.info:pos(x0, y0 + S + 6) r.info:show()
        return true
    end
    -- is the target on this floor?
    local tmid = G.map_pick(t.zid, t.x, t.y, nil)
    if here then
        G.rd_face(r.me) place(r.me, me.x, me.y, 13)
        if tmid == mid then place(r.dot, t.x, t.y, 11) else r.dot:hide() end
        local dx, dy = t.x - me.x, t.y - me.y
        local dist = math.sqrt(dx * dx + dy * dy)
        local dir = C.RD_DIRS[math.floor(((math.deg(math.atan2(dx, dy)) + 360) % 360 + 22.5) / 45) % 8 + 1]
        r.info:text(dist < 6 and "You're here" or
            string.format('%d yalms %s%s', math.floor(dist + 0.5), dir, tmid ~= mid and '  (another floor or area)' or ''))
    else
        r.me:hide()
        place(r.dot, t.x, t.y, 11)
        if inside and info.zone == t.zid then
            r.info:text('Step out of your Mog House to see where you are')
        else
            r.info:text('Go to ' .. zname)
        end
    end
    r.info:pos(x0, y0 + S + 6) r.info:show()
    return true
end

---------------------------------------------------------------- list windows (Timers, Currency, Emotes)
-- One simple window type: title, optional tabs, a scrolling list of lines, two buttons and a hint.
-- spec = {name, title, pos = settings key, rows, tabs, lines = function(win) -> {{text, ...}},
--         click = function(win, line, right), hint = function(win) -> text}
G.lw = {}

function G.lw_new(spec)
    local w = {spec = spec, open = false, tab = spec.tabs and spec.tabs[1], scroll = 0, rows = {}, tabs = {},
               icons = {}, lines = {}}
    G.lw[spec.name] = w
    return w
end

function G.lw_create(w)
    local sp = w.spec
    w.panel = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 520},
                          texture = {path = C.ICON_DIR .. C.PANEL, fit = false}, draggable = false})
    w.title = ffxi_title(sp.title)
    w.close = ffxi_button(new_box(' X ', 4))
    w.close:bold(true)
    for i, t in ipairs(sp.tabs or {}) do w.tabs[i] = ffxi_button(new_box(t, 4)) end
    for i = 1, sp.rows do
        w.rows[i] = ffxi_text(new_box('', 2))
        if sp.icons then
            w.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 18, height = 18},
                                     texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        end
    end
    w.up   = ffxi_button(new_box(' Up ', 4))
    w.down = ffxi_button(new_box(' Down ', 4))
    w.info = ffxi_text(new_box('', 4))
end

function G.lw_show(w, on)
    local all = {w.panel, w.title, w.close, w.up, w.down, w.info}
    for _, b in ipairs(w.tabs) do all[#all + 1] = b end
    for _, b in ipairs(w.rows) do all[#all + 1] = b end
    for _, b in ipairs(all) do if on then b:show() else b:hide() end end
    if not on then for _, b in ipairs(w.icons) do b:hide() end end
end

function G.lw_draw(w)
    if not w.open then return end
    local sp = w.spec
    local x, y = settings[sp.pos].x, settings[sp.pos].y
    w.panel:pos(x - 10, y - 10)
    w.title:pos(x - 4, y - 6)
    w.close:pos(x + 352, y - 5)
    local top = y + 30
    if sp.tabs then
        local cx = x
        for i, t in ipairs(sp.tabs) do
            w.tabs[i]:pos(cx, y + 30)
            ffxi_tab(w.tabs[i], t == w.tab)
            cx = cx + #t * 7 + 24
        end
        top = y + 62
    end
    w.lines = sp.lines(w) or {}
    local max_scroll = math.max(0, #w.lines - sp.rows)
    w.scroll = math.max(0, math.min(w.scroll, max_scroll))
    local ix = sp.icons and 24 or 0
    for r = 1, sp.rows do
        local ln = w.lines[w.scroll + r]
        local row = w.rows[r]
        local ry = top + (r - 1) * 20
        row:text(string.format('%-' .. (sp.icons and 43 or 46) .. 's', ln and ln.text:sub(1, sp.icons and 43 or 46) or ''))
        row:pos(x + ix, ry)
        if ln and ln.header then row:color(C.col('accent'))
        elseif ln and ln.dim then row:color(150, 150, 160)
        else row:color(235, 238, 248) end
        if sp.icons then
            if ln and ln.icon then w.icons[r]:path(ln.icon) w.icons[r]:pos(x, ry) w.icons[r]:show()
            else w.icons[r]:hide() end
        end
    end
    local by = top + sp.rows * 20 + 6
    w.up:pos(x, by)
    w.down:pos(x + 50, by)
    w.info:text(sp.hint and sp.hint(w) or '')
    w.info:pos(x, by + 26)
end

function G.lw_open(w, on)
    w.open = on
    if on then
        if w.spec.on_open then w.spec.on_open(w) end
        w.scroll = 0
        G.lw_show(w, true)
        G.lw_draw(w)
        if LAYER.raise then LAYER.raise(w.spec.name) end
    else
        G.lw_show(w, false)
    end
end

function G.lw_mouse(w, type, x, y, delta)
    if not w.open then return false end
    if type == 10 then
        if w.panel:hover(x, y) then w.scroll = w.scroll + (delta > 0 and -3 or 3) G.lw_draw(w) return true end
        return false
    end
    if type ~= 1 and type ~= 4 then return false end
    local right = type == 4
    if w.close:hover(x, y) then G.lw_open(w, false) return true end
    for i, t in ipairs(w.spec.tabs or {}) do
        if w.tabs[i]:hover(x, y) then w.tab, w.scroll = t, 0 G.lw_draw(w) return true end
    end
    if w.up:hover(x, y) then w.scroll = w.scroll - w.spec.rows G.lw_draw(w) return true end
    if w.down:hover(x, y) then w.scroll = w.scroll + w.spec.rows G.lw_draw(w) return true end
    for r = 1, w.spec.rows do
        local ln = w.lines[w.scroll + r]
        if ln and (w.rows[r]:hover(x, y) or (w.icons[r] and w.icons[r]:hover(x, y))) then
            if w.spec.click then w.spec.click(w, ln, right, x, y) end
            G.lw_draw(w)
            return true
        end
    end
    return w.panel:hover(x, y)
end

---------------------------------------------------------------- times
-- Japan time is UTC+9 with no daylight saving. Daily reset = 00:00 JST; weekly = Monday 00:00 JST.
function G.tm_next(weekday)
    local now = os.time()
    local jst = os.date('!*t', now + 9 * 3600)
    local secs = jst.hour * 3600 + jst.min * 60 + jst.sec
    local left = 86400 - secs
    if weekday then
        -- os.date wday: 1 = Sunday, 2 = Monday
        local days = (weekday - jst.wday - 1) % 7
        left = left + days * 86400
    end
    return left
end

function G.tm_fmt(sec)
    sec = math.max(0, math.floor(sec))
    local d = math.floor(sec / 86400)
    local h = math.floor(sec % 86400 / 3600)
    local m = math.floor(sec % 3600 / 60)
    if d > 0 then return string.format('%dd %dh %02dm', d, h, m) end
    if h > 0 then return string.format('%dh %02dm', h, m) end
    return string.format('%dm %02ds', m, sec % 60)
end

-- Vana'diel: one game minute = 2.4 real seconds, one game day = 57.6 real minutes
function G.vana()
    local inf = windower.ffxi.get_info() or {}
    local t = inf.time or 0
    local day = inf.day and res.days[inf.day] and res.days[inf.day].en or '?'
    local moon = inf.moon or 0
    local phase = inf.moon_phase and res.moon_phases and res.moon_phases[inf.moon_phase]
    return t, day, moon, phase and phase.en or ''
end

---------------------------------------------------------------- alarms
-- alarms live in data/alarms.lua: {{kind = 'real'|'vana'|'once', at = 'HH:MM' or os.time, text}}
function G.al_list()
    if not G.alarms then
        G.alarms = {}
        local f = C.DATA .. 'alarms.lua'
        if windower.file_exists(f) then
            local fn = loadfile(f)
            local ok, t = false, nil
            if fn then ok, t = pcall(fn) end
            if ok and type(t) == 'table' then G.alarms = t end
        end
    end
    return G.alarms
end

function G.al_save()
    local L = {'-- Hydaelyn alarms', 'return {'}
    for _, e in ipairs(G.al_list()) do
        L[#L + 1] = string.format('    {kind = %q, at = %s, text = %q, last = %s},', e.kind,
            type(e.at) == 'number' and tostring(e.at) or string.format('%q', e.at), e.text or '',
            e.last and (type(e.last) == 'number' and tostring(e.last) or string.format('%q', e.last)) or 'nil')
    end
    L[#L + 1] = '}'
    local fh = io.open(C.DATA .. 'alarms.lua', 'w')
    if fh then fh:write(table.concat(L, '\n') .. '\n') fh:close() end
end

function G.al_add(args)
    local a = args[1] and args[1]:lower()
    local list = G.al_list()
    if a == 'clear' then G.alarms = {} G.al_save() msg('Alarms cleared.') return end
    if a == 'in' and args[2] then
        local n, u = args[2]:match('^(%d+)([smh]?)$')
        if not n then msg('Use: //hy alarm in 10m <text>') return end
        local mult = (u == 's') and 1 or (u == 'h') and 3600 or 60
        local text = table.concat(args, ' ', 3)
        list[#list + 1] = {kind = 'once', at = os.time() + tonumber(n) * mult, text = text ~= '' and text or 'Alarm'}
    elseif a == 'vana' and args[2] and args[2]:match('^%d+:%d+$') then
        local text = table.concat(args, ' ', 3)
        list[#list + 1] = {kind = 'vana', at = args[2], text = text ~= '' and text or 'Alarm'}
    elseif a and a:match('^%d+:%d+$') then
        local text = table.concat(args, ' ', 2)
        list[#list + 1] = {kind = 'real', at = a, text = text ~= '' and text or 'Alarm'}
    else
        msg('//hy alarm 20:00 <text>  |  in 10m <text>  |  vana 06:00 <text>  |  clear')
        return
    end
    G.al_save()
    msg('Alarm set: ' .. list[#list].text)
    if G.lw.timers and G.lw.timers.open then G.lw_draw(G.lw.timers) end
end

function G.al_desc(e)
    if e.kind == 'once' then return 'in ' .. G.tm_fmt(e.at - os.time()) end
    if e.kind == 'vana' then return "Vana'diel " .. e.at .. ' daily' end
    return e.at .. ' every day'
end

-- big centered message (alarms and the pull countdown share it)
function G.big(text, secs, r, g, b)
    if not G.bigbox then
        G.bigbox = new_box('', 10)
        G.bigbox:size(28) G.bigbox:bold(true) G.bigbox:bg_alpha(0)
        G.bigbox:stroke_width(3) G.bigbox:stroke_alpha(255)
    end
    G.bigbox:text(text)
    G.bigbox:color(r or 255, g or 230, b or 150)
    local w = #text * 16
    G.bigbox:pos(G.screen.w / 2 - w / 2, G.screen.h * 0.28)
    G.bigbox:show()
    G.big_until = os.clock() + (secs or 4)
end

function G.al_tick()
    local list = G.al_list()
    if #list == 0 then return end
    local now = os.time()
    local hm = os.date('%H:%M', now)
    local vt = G.vana()
    local vhm = string.format('%02d:%02d', math.floor(vt / 60), vt % 60)
    local keep, changed = {}, false
    for _, e in ipairs(list) do
        local fire = false
        if e.kind == 'once' then
            fire = now >= e.at
        elseif e.kind == 'real' then
            fire = (hm == e.at and e.last ~= os.date('%Y%m%d', now))
            if fire then e.last = os.date('%Y%m%d', now) changed = true end
        elseif e.kind == 'vana' then
            fire = (vhm == e.at and (not e.last or now - e.last > 120))
            if fire then e.last = now changed = true end
        end
        if fire then
            msg('Alarm: ' .. e.text)
            G.big('Alarm: ' .. e.text, 6, 255, 210, 120)
            if windower.play_sound and windower.file_exists(C.ICON_DIR .. 'alarm.wav') then
                windower.play_sound(C.ICON_DIR .. 'alarm.wav')
            end
        end
        if not (fire and e.kind == 'once') then keep[#keep + 1] = e else changed = true end
    end
    if changed then G.alarms = keep G.al_save() end
end

---------------------------------------------------------------- Timers window
G.lw_new({
    name = 'timers', title = 'Timers', pos = 'timerswin', rows = 18, tabs = {'Times', 'Alarms', 'Checklist'},
    lines = function(w)
        local L = {}
        if w.tab == 'Times' then
            local vt, day, moon, phase = G.vana()
            L[#L + 1] = {text = "Vana'diel", header = true}
            L[#L + 1] = {text = string.format('  %02d:%02d  %s', math.floor(vt / 60), vt % 60, day)}
            L[#L + 1] = {text = string.format('  Moon %d%%  %s', moon, phase)}
            L[#L + 1] = {text = string.format('  Next day in %s', G.tm_fmt((1440 - vt) * 2.4))}
            L[#L + 1] = {text = 'Resets', header = true}
            L[#L + 1] = {text = '  Daily (Japan midnight)   ' .. G.tm_fmt(G.tm_next())}
            L[#L + 1] = {text = '  Weekly (Monday, Japan)   ' .. G.tm_fmt(G.tm_next(2))}
            L[#L + 1] = {text = '    RoE weekly, Sparks and Accolade', dim = true}
            L[#L + 1] = {text = '    limits, Conquest tally', dim = true}
            L[#L + 1] = {text = 'Your time', header = true}
            L[#L + 1] = {text = '  ' .. os.date('%A %H:%M')}
        elseif w.tab == 'Checklist' then
            local list = G.ck_list()
            for _, kind in ipairs({'daily', 'weekly'}) do
                local any = false
                for i, e in ipairs(list) do
                    if e.kind == kind then
                        if not any then
                            L[#L + 1] = {text = kind == 'daily' and 'Daily' or 'Weekly', header = true}
                            any = true
                        end
                        local done = G.ck_done(e)
                        L[#L + 1] = {text = (done and '  [x] ' or '  [ ] ') .. e.text, ci = i, dim = done}
                    end
                end
            end
            if #list == 0 then
                L[#L + 1] = {text = 'Nothing on your list yet.', dim = true}
                L[#L + 1] = {text = '//hy todo daily Login points', dim = true}
                L[#L + 1] = {text = '//hy todo weekly Ambuscade', dim = true}
            end
        else
            local list = G.al_list()
            for i, e in ipairs(list) do
                L[#L + 1] = {text = e.text, ai = i}
                L[#L + 1] = {text = '    ' .. G.al_desc(e), ai = i, dim = true}
            end
            if #list == 0 then
                L[#L + 1] = {text = 'No alarms.', dim = true}
                L[#L + 1] = {text = '//hy alarm 20:00 Check the AH', dim = true}
                L[#L + 1] = {text = '//hy alarm in 10m Boat leaves', dim = true}
                L[#L + 1] = {text = '//hy alarm vana 06:00 Shop opens', dim = true}
            end
        end
        return L
    end,
    click = function(w, ln, right)
        if ln.ai and right then table.remove(G.al_list(), ln.ai) G.al_save() end
        if ln.ci then
            local l = G.ck_list()
            local e = l[ln.ci]
            if right then table.remove(l, ln.ci)
            elseif e then e.done = (not G.ck_done(e)) and os.time() or nil end
            G.fsave('checklist', l)
        end
    end,
    hint = function(w)
        if w.tab == 'Checklist' then return 'Click to tick, right-click to delete.\n//hy todo daily|weekly <text> adds one.' end
        return w.tab == 'Alarms' and 'Right-click an alarm to delete it.\n//hy alarm ... adds one.'
            or 'Resets are in Japan time (UTC+9).'
    end,
})

---------------------------------------------------------------- small save files (per character)
-- write a plain Lua table to data/<base>_<Character>.lua and read it back
function G.ser(v, ind)
    ind = ind or ''
    local t = type(v)
    if t == 'number' or t == 'boolean' then return tostring(v) end
    if t == 'string' then return string.format('%q', v) end
    if t ~= 'table' then return 'nil' end
    local L, n = {'{'}, #v
    for i = 1, n do L[#L + 1] = ind .. '    ' .. G.ser(v[i], ind .. '    ') .. ',' end
    local keys = {}
    for k in pairs(v) do if type(k) == 'string' then keys[#keys + 1] = k end end
    table.sort(keys)
    for _, k in ipairs(keys) do
        L[#L + 1] = ind .. '    [' .. string.format('%q', k) .. '] = ' .. G.ser(v[k], ind .. '    ') .. ','
    end
    L[#L + 1] = ind .. '}'
    return table.concat(L, '\n')
end

function G.cfile(base)
    local p = windower.ffxi.get_player()
    return C.DATA .. base .. '_' .. (p and p.name or 'unknown') .. '.lua'
end

function G.fload(base)
    local f = G.cfile(base)
    if windower.file_exists(f) then
        local fn = loadfile(f)
        local ok, t = false, nil
        if fn then ok, t = pcall(fn) end
        if ok and type(t) == 'table' then return t end
    end
    return {}
end

function G.fsave(base, t)
    local fh = io.open(G.cfile(base), 'w')
    if fh then fh:write('-- Hydaelyn ' .. base .. '\nreturn ' .. G.ser(t) .. '\n') fh:close() end
end

---------------------------------------------------------------- checklist (daily / weekly)
-- Your own to-do list in the Timers window. Ticks clear themselves at the daily or
-- weekly reset (Japan midnight; weekly on Monday).
function G.ck_list()
    if not G.ck or G.ck_who ~= (windower.ffxi.get_player() or {}).name then
        G.ck = G.fload('checklist')
        G.ck_who = (windower.ffxi.get_player() or {}).name
    end
    return G.ck
end

function G.ck_last_reset(kind)
    local now = os.time()
    if kind == 'weekly' then return now - (7 * 86400 - G.tm_next(2)) end
    return now - (86400 - G.tm_next())
end

function G.ck_done(e) return e.done and e.done >= G.ck_last_reset(e.kind) end

function G.ck_add(args)
    local kind = args[1] and args[1]:lower()
    if kind ~= 'daily' and kind ~= 'weekly' then
        msg('//hy todo daily <text>  or  //hy todo weekly <text>')
        return
    end
    local text = table.concat(args, ' ', 2)
    if text == '' then msg('Add some text, like: //hy todo weekly Ambuscade') return end
    local l = G.ck_list()
    l[#l + 1] = {kind = kind, text = text}
    G.fsave('checklist', l)
    msg('Added ' .. kind .. ': ' .. text)
    local w = G.lw.timers
    w.tab = 'Checklist'
    if w.open then G.lw_draw(w) else G.lw_open(w, true) end
end

---------------------------------------------------------------- Currency window
G.cur = {data = {}}
function G.cur_packet(id, data)
    local ok, p = pcall(packets.parse, 'incoming', data)
    if not ok or not p then return end
    for k, v in pairs(p) do
        if type(k) == 'string' and type(v) == 'number' and not k:find('^_') and k ~= 'Daily Tally' then
            G.cur.data[k] = v
        end
    end
    if G.lw.currency and G.lw.currency.open then G.lw_draw(G.lw.currency) end
end

G.lw_new({
    name = 'currency', title = 'Currency', pos = 'currencywin', rows = 20,
    on_open = function()
        -- same requests the game sends when you open its Currencies menu
        pcall(function() packets.inject(packets.new('outgoing', 0x10F, {})) end)
        pcall(function() packets.inject(packets.new('outgoing', 0x115, {})) end)
    end,
    lines = function(w)
        local L = {}
        local items = windower.ffxi.get_items() or {}
        L[#L + 1] = {text = string.format('%-30s %13s', 'Gil', tostring(items.gil or '?'))}
        local names = {}
        for k, v in pairs(G.cur.data) do if v > 0 then names[#names + 1] = k end end
        table.sort(names)
        for _, k in ipairs(names) do
            L[#L + 1] = {text = string.format('%-30s %13s', k:sub(1, 30), tostring(G.cur.data[k]))}
        end
        if #names == 0 then L[#L + 1] = {text = 'Waiting for the game to send your points...', dim = true} end
        return L
    end,
    hint = function() return 'Only currencies you have show here.' end,
})

---------------------------------------------------------------- Teleport menu
-- Your warp items and spells in one list, with what's ready. Click to use.
C.TP_ITEMS = {'Warp Ring', 'Warp Cudgel', 'Instant Warp', 'Instant Retrace', 'Dim. Ring (Holla)',
              'Dim. Ring (Dem)', 'Dim. Ring (Mea)', 'Nexus Cape', 'Tavnazian Ring', 'Olduum Ring',
              'Trizek Ring', 'Vocation Ring', 'Facility Ring', 'Caliber Ring', 'Homing Ring', 'Return Ring'}
C.TP_SPELLS = {'Warp', 'Warp II', 'Retrace', 'Escape', 'Teleport-Holla', 'Teleport-Dem', 'Teleport-Mea',
               'Teleport-Altep', 'Teleport-Yhoat', 'Teleport-Vahzl', 'Recall-Jugner', 'Recall-Pashh',
               'Recall-Meriph'}
C.SLOT_CMD = {[0] = 'main', [1] = 'sub', [2] = 'range', [3] = 'ammo', [4] = 'head', [5] = 'body', [6] = 'hands',
              [7] = 'legs', [8] = 'feet', [9] = 'neck', [10] = 'waist', [11] = 'ear1', [12] = 'ear2',
              [13] = 'ring1', [14] = 'ring2', [15] = 'back'}
G.tp = {}

function G.tp_ids()
    if not G.tp.ids then
        local want, ids = {}, {}
        for _, n in ipairs(C.TP_ITEMS) do want[n:lower()] = true end
        for id, it in pairs(res.items) do
            if type(it) == 'table' and it.en and want[it.en:lower()] then ids[id] = it end
        end
        G.tp.ids = ids
    end
    return G.tp.ids
end

-- what you have: items in any bag (with charges / time left), spells you know
function G.tp_scan()
    local out = {}
    local ok, ext = pcall(require, 'extdata')
    local now = os.time()
    local seen = {}
    for _, items in pairs(windower.ffxi.get_items() or {}) do
        if type(items) == 'table' then
            for k, it in pairs(items) do
                local r = type(k) == 'number' and type(it) == 'table' and G.tp_ids()[it.id]
                if r and not seen[it.id] then
                    seen[it.id] = true
                    local e = {name = r.en, id = it.id, kind = 'item', where = items}
                    if ok and ext and it.extdata then
                        local d_ok, d = pcall(ext.decode, it)
                        if d_ok and type(d) == 'table' then
                            e.charges = d.charges_remaining
                            if d.next_use_time and d.next_use_time > now then e.wait = d.next_use_time - now end
                        end
                    end
                    out[#out + 1] = e
                end
            end
        end
    end
    local known = windower.ffxi.get_spells() or {}
    local recasts = windower.ffxi.get_spell_recasts() or {}
    for _, n in ipairs(C.TP_SPELLS) do
        local sp = res.spells:with('en', n)
        if sp and known[sp.id] then
            local left = (recasts[sp.recast_id or sp.id] or 0) / 60
            out[#out + 1] = {name = n, id = sp.id, kind = 'spell', wait = left > 0 and left or nil}
        end
    end
    G.tp.list = out
    return out
end

function G.tp_time(sec)
    sec = math.floor(sec)
    if sec >= 3600 then return string.format('%dh %02dm', math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
    if sec >= 60 then return string.format('%dm %02ds', math.floor(sec / 60), sec % 60) end
    return sec .. 's'
end

-- use one: spells are cast; gear is put on, then used once the game allows it
function G.tp_use(e)
    if e.kind == 'spell' then C.run('/ma "' .. e.name .. '" <me>') return end
    local r = res.items[e.id]
    local slot
    for sid in pairs((r and r.slots) or {}) do slot = slot or C.SLOT_CMD[sid] end
    if not slot then C.run('/item "' .. e.name .. '" <me>') return end
    local delay = (r.cast_delay or 8) + 1
    msg(string.format('Putting on %s, using it in %ds...', e.name, delay))
    C.run('/equip ' .. slot .. ' "' .. e.name .. '"')
    coroutine.schedule(function() C.run('/item "' .. e.name .. '" <me>') end, delay)
end

G.lw_new({
    name = 'teleport', title = 'Teleport', pos = 'teleportwin', rows = 16, tabs = {'Teleport'},
    on_open = function(w) G.tp_scan() end,
    lines = function(w)
        local L = {}
        local list = G.tp.list or G.tp_scan()
        for _, kind in ipairs({'item', 'spell'}) do
            local any = false
            for _, e in ipairs(list) do
                if e.kind == kind then
                    if not any then L[#L + 1] = {text = kind == 'item' and 'Items' or 'Spells', header = true} any = true end
                    local state = e.wait and ('in ' .. G.tp_time(e.wait)) or 'Ready'
                    if e.charges then state = state .. string.format('  (%d left)', e.charges) end
                    L[#L + 1] = {text = string.format('  %-24s %s', e.name:sub(1, 24), state), tp = e, dim = e.wait ~= nil}
                end
            end
        end
        if #L == 0 then L[#L + 1] = {text = 'No warp items or spells found.', dim = true} end
        return L
    end,
    click = function(w, ln, right)
        if ln.tp and not right then
            if ln.tp.wait then msg(ln.tp.name .. ' is not ready yet.') else G.tp_use(ln.tp) G.lw_open(w, false) end
        end
    end,
    hint = function(w) return 'Click to use. Gear is put on first, then used.\nTimes update when you reopen this.' end,
})

---------------------------------------------------------------- Places (content entries + your own pins)
-- Where things start, with [Find] on the map. Pin your own spots: //hy pin <name>
-- (or target an NPC and //hy pin to save where they stand).
C.PLACES = {
    {'Ambuscade',            'Gorpa-Masorpa',          249, -27.584, 52.565},
    {'Monstrosity',          "Odyssean Passage",       236, 81.578, -231.082},
    {'Monstrosity',          "Odyssean Passage",       231, 82.273, 41.176},
    {'Monstrosity',          "Odyssean Passage",       240, 221.107, 223.535},
    {"Escha - Zi'Tah",       'Undulating Confluence',  126, -204.531, 75.318},
    {"Escha - Ru'Aun",       'Undulating Confluence',  25, -48.908, 572.269},
    {'Dynamis - Bastok',     'Trail Markings',         234, 99, -67},
    {"Dynamis - San d'Oria", 'Trail Markings',         230, 139, 122},
    {'Dynamis - Windurst',   'Trail Markings',         239, -216, -94},
    {'Dynamis - Jeuno',      'Trail Markings',         243, 35, -51},
    {'Dynamis - Beaucedine', 'Trail Markings',         111, -284, -422},
    {'Dynamis - Xarcabard',  'Trail Markings',         112, 570, -272},
    {'Records of Eminence',  'Fhelm Jobeizat',         241, 89.049, -46.195},
    {'Assault orders',       'Famad',                  50, 134.098, -43.759},
}

function G.pl_zone(zid) return res.zones[zid] and res.zones[zid].en or ('Zone ' .. zid) end

function G.pl_pins()
    local who = (windower.ffxi.get_player() or {}).name
    if not G.pins or G.pins_who ~= who then G.pins = G.fload('pins') G.pins_who = who end
    return G.pins
end

function G.pl_pin(args)
    local info = windower.ffxi.get_info()
    local name = table.concat(args, ' ')
    local t = windower.ffxi.get_mob_by_target('t')
    local spot = (t and name == '' and t.spawn_type ~= 13) and t or windower.ffxi.get_mob_by_target('me')
    if not (info and spot) then return end
    if name == '' then name = spot.name or 'Pin' end
    local l = G.pl_pins()
    l[#l + 1] = {name = name, zid = info.zone, x = spot.x, y = spot.y}
    G.fsave('pins', l)
    msg('Pinned "' .. name .. '" in ' .. G.pl_zone(info.zone) .. '. See it in Places.')
end

G.lw_new({
    name = 'places', title = 'Places', pos = 'placeswin', rows = 18, tabs = {'Content', 'My pins'},
    lines = function(w)
        local L = {}
        if w.tab == 'Content' then
            local last
            for _, e in ipairs(C.PLACES) do
                if e[1] ~= last then L[#L + 1] = {text = e[1], header = true} last = e[1] end
                L[#L + 1] = {text = string.format('  %s, %s  [Find]', e[2], G.pl_zone(e[3])),
                             loc = {zid = e[3], x = e[4], y = e[5], label = e[2], zone = G.pl_zone(e[3])}}
            end
        else
            for i, e in ipairs(G.pl_pins()) do
                L[#L + 1] = {text = string.format('%s, %s  [Find]', e.name, G.pl_zone(e.zid)), pi = i,
                             loc = {zid = e.zid, x = e.x, y = e.y, label = e.name, zone = G.pl_zone(e.zid)}}
            end
            if #L == 0 then
                L[#L + 1] = {text = 'No pins yet.', dim = true}
                L[#L + 1] = {text = '//hy pin <name> saves where you stand.', dim = true}
                L[#L + 1] = {text = 'Target an NPC, then //hy pin, to save them.', dim = true}
            end
        end
        return L
    end,
    click = function(w, ln, right)
        if right and ln.pi then
            table.remove(G.pl_pins(), ln.pi)
            G.fsave('pins', G.pl_pins())
        elseif ln.loc and not right then
            G.rd_set(ln.loc)
        end
    end,
    hint = function(w)
        return w.tab == 'Content' and 'Click to see the spot on the map.\nPositions come from LandSandBoat.'
            or 'Click: map. Right-click: delete.\n//hy pin <name> adds one.'
    end,
})

---------------------------------------------------------------- backup / restore
-- One file with everything you set up: bars, keys, settings, gear sets, layouts,
-- checklist, pins, alarms and tracked quests. Copy it to another PC, then //hy restore.
C.BACKUP_DIR = windower.addon_path .. 'backups/'

function G.bk_files()
    local out = {}
    local function add_dir(rel)
        for _, n in ipairs(windower.get_dir(windower.addon_path .. rel) or {}) do
            if n:match('%.lua$') or n:match('%.xml$') then out[#out + 1] = rel .. n end
        end
    end
    add_dir('data/jobs/')
    for _, n in ipairs(windower.get_dir(C.DATA) or {}) do
        if n:match('^keys%.lua$') or n:match('^settings%.xml$') or n:match('^alarms%.lua$')
           or n:match('^gearsets_.*%.lua$') or n:match('^layouts_.*%.lua$') or n:match('^checklist_.*%.lua$')
           or n:match('^pins_.*%.lua$') or n:match('^tracked_.*%.lua$') then
            out[#out + 1] = 'data/' .. n
        elseif not n:find('%.') and windower.dir_exists(C.DATA .. n) and n ~= 'jobs' then
            add_dir('data/' .. n .. '/')      -- per-character bar folders
        end
    end
    return out
end

function G.backup()
    if not windower.dir_exists(C.BACKUP_DIR) then windower.create_dir(C.BACKUP_DIR) end
    local t = {version = _addon.version, made = os.date('%Y-%m-%d %H:%M'), files = {}}
    local n = 0
    for _, rel in ipairs(G.bk_files()) do
        local f = io.open(windower.addon_path .. rel, 'rb')
        if f then t.files[rel] = f:read('*a') f:close() n = n + 1 end
    end
    local name = 'Hydaelyn_backup_' .. os.date('%Y-%m-%d_%H%M') .. '.lua'
    local fh = io.open(C.BACKUP_DIR .. name, 'w')
    if not fh then msg('Could not write the backup.') return end
    fh:write('-- Hydaelyn backup. Put it in addons/Hydaelyn/backups/ on any PC, then //hy restore\nreturn ' .. G.ser(t) .. '\n')
    fh:close()
    msg(string.format('Backed up %d files to backups/%s', n, name))
end

function G.restore(name)
    local list = {}
    for _, n in ipairs(windower.get_dir(C.BACKUP_DIR) or {}) do
        if n:match('^Hydaelyn_backup_.*%.lua$') then list[#list + 1] = n end
    end
    table.sort(list)
    if #list == 0 then msg('No backups in addons/Hydaelyn/backups/.') return end
    local pick = list[#list]
    if name and name ~= '' then
        pick = nil
        for _, n in ipairs(list) do if n:find(name, 1, true) then pick = n end end
        if not pick then msg('No backup matching "' .. name .. '".') return end
    end
    local fn = loadfile(C.BACKUP_DIR .. pick)
    local ok, t = false, nil
    if fn then ok, t = pcall(fn) end
    if not ok or type(t) ~= 'table' or type(t.files) ~= 'table' then msg('That backup could not be read.') return end
    G.backup()   -- keep what you had, just in case
    local n = 0
    for rel, text in pairs(t.files) do
        if type(rel) == 'string' and rel:match('^data/[%w_%-%./ ]+$') and not rel:find('%.%.') then
            local dir = (windower.addon_path .. rel):match('^(.*/)')
            if dir and not windower.dir_exists(dir) then windower.create_dir(dir) end
            local f = io.open(windower.addon_path .. rel, 'wb')
            if f then f:write(text) f:close() n = n + 1 end
        end
    end
    msg(string.format('Restored %d files from %s. Reloading...', n, pick))
    windower.send_command('lua r hydaelyn')
end

---------------------------------------------------------------- warnings (low HP, buffs wearing off)
G.wn = {hp_low = false, warned = {}}

function G.wn_tick()
    local p = windower.ffxi.get_player()
    if not p or not visible then return end
    local function alert(text, r, g, b)
        G.big(text, 3, r, g, b)
        if windower.play_sound and windower.file_exists(C.ICON_DIR .. 'warn.wav') then
            windower.play_sound(C.ICON_DIR .. 'warn.wav')
        end
    end
    local lim = tonumber(settings.warn_hp) or 0
    local hpp = p.vitals and p.vitals.hpp or 100
    if lim > 0 and hpp > 0 and hpp < lim then
        if not G.wn.hp_low then G.wn.hp_low = true alert('LOW HP  ' .. hpp .. '%', 255, 90, 90) end
    elseif hpp >= lim + 5 then
        G.wn.hp_low = false
    end
    local watch = {}
    for n in tostring(settings.warn_buffs or ''):gmatch('[^,]+') do
        n = n:gsub('^%s+', ''):gsub('%s+$', ''):lower()
        if n ~= '' then watch[n] = true end
    end
    local now = os.time()
    for _, e in ipairs(G.ms.ends or {}) do
        local b = res.buffs[e.id]
        local nm = b and b.en
        if nm and watch[nm:lower()] and e.ends then
            local left = e.ends - now
            local key = e.id .. ':' .. math.floor(e.ends)
            if left > 0 and left <= 10 and not G.wn.warned[key] then
                G.wn.warned[key] = true
                alert(nm .. ' wearing off', 255, 220, 120)
            end
        end
    end
end

---------------------------------------------------------------- import FFXI macros
-- //hy import <book> <set>: your Ctrl macros go on bar 3, Alt macros on bar 4.
function G.mc_user_dir()
    local base = (windower.ffxi_path or '') .. 'USER/'
    local p = windower.ffxi.get_player()
    if p and p.id then
        for _, f in ipairs({string.format('%x', p.id), string.format('%X', p.id)}) do
            if windower.dir_exists(base .. f) then return base .. f .. '/' end
        end
    end
    local dirs = {}
    for _, n in ipairs(windower.get_dir(base) or {}) do
        if windower.dir_exists(base .. n) and windower.file_exists(base .. n .. '/mcr.dat') then dirs[#dirs + 1] = n end
    end
    if #dirs == 1 then return base .. dirs[1] .. '/' end
    return nil, dirs
end

function G.mc_line(raw)
    local s = raw
    if windower.convert_auto_trans then
        local ok, t = pcall(windower.convert_auto_trans, s)
        if ok and t then s = t end
    end
    s = s:gsub('[{]([^}]*)[}]', '"%1"')          -- auto-translate phrases become "Name"
    s = s:gsub('\239\39(.-)\239\40', '"%1"')   -- same, with the game's bracket marks
    s = s:gsub('[%z\1-\31\127-\255]', '')
    s = s:gsub('^%s+', ''):gsub('%s+$', '')
    if s:lower():sub(1, 9) == '/console ' then s = '//' .. s:sub(10) end
    return s
end

function G.mc_import(args)
    local book, set = tonumber(args[1]), tonumber(args[2])
    if not book or not set or book < 1 or book > 20 or set < 1 or set > 10 then
        msg('//hy import <book 1-20> <set 1-10>   (Ctrl macros go on bar 3, Alt on bar 4)')
        return
    end
    local dir, dirs = G.mc_user_dir()
    if not dir then
        msg('Could not find your FFXI macro folder' .. (dirs and #dirs > 1 and ' (more than one character folder)' or '') .. '.')
        return
    end
    local idx = (book - 1) * 10 + (set - 1)
    local file = dir .. (idx == 0 and 'mcr.dat' or ('mcr' .. idx .. '.dat'))
    local f = io.open(file, 'rb')
    if not f then msg('No macro file for book ' .. book .. ' set ' .. set .. '.') return end
    local data = f:read('*a')
    f:close()
    if #data < 24 + 20 * 380 then msg('That macro file looks empty.') return end
    G.backup()
    local count = 0
    for m = 0, 19 do
        local base = 24 + m * 380
        local lines = {}
        for l = 0, 5 do
            local raw = data:sub(base + 4 + l * 61 + 1, base + 4 + (l + 1) * 61):match('^([^%z]*)')
            local s = raw and G.mc_line(raw) or ''
            if s ~= '' then lines[#lines + 1] = s end
        end
        local name = G.mc_line((data:sub(base + 370 + 1, base + 380):match('^([^%z]*)')) or '')
        local b, i = m < 10 and 3 or 4, m % 10 + 1
        bars[b] = bars[b] or {}
        for k = 1, 10 do bars[b][k] = bars[b][k] or {} end
        if #lines > 0 then
            bars[b][i] = {label = (name ~= '' and name or ('M' .. (m % 10 + 1))):sub(1, 8), cmd = table.concat(lines, ' | ')}
            count = count + 1
        end
    end
    save_bars()
    refresh()
    msg(string.format('Imported %d macros from book %d set %d (Ctrl -> bar 3, Alt -> bar 4). A backup was made first.', count, book, set))
end

---------------------------------------------------------------- Crafting log
-- Recipes by craft and level (data/recipes.lua). Click a recipe to see what goes in
-- and how many of each you have. //hy craft <text> searches every craft.
C.CRAFTS = {{'WW', 'Woodworking', 'woodworking'}, {'SMT', 'Smithing', 'smithing'},
            {'GSM', 'Goldsmithing', 'goldsmithing'}, {'CLT', 'Clothcraft', 'clothcraft'},
            {'LTH', 'Leathercraft', 'leathercraft'}, {'BON', 'Bonecraft', 'bonecraft'},
            {'ALC', 'Alchemy', 'alchemy'}, {'CUL', 'Cooking', 'cooking'}}
G.cr = {}

function G.cr_data()
    if not G.cr.list then
        local f = C.DATA .. 'recipes.lua'
        local fn = windower.file_exists(f) and loadfile(f)
        local ok, t = false, nil
        if fn then ok, t = pcall(fn) end
        G.cr.list = (ok and type(t) == 'table') and t or {}
        for _, r in ipairs(G.cr.list) do
            local best, lv = 1, 0
            for i = 1, 8 do if (r.l[i] or 0) > lv then best, lv = i, r.l[i] end end
            r.main, r.lv = best, lv
        end
        table.sort(G.cr.list, function(a, b)
            if a.lv ~= b.lv then return a.lv < b.lv end
            return a.n < b.n
        end)
    end
    return G.cr.list
end

-- how many of each item you carry, in every bag
function G.cr_count()
    local have = {}
    for _, items in pairs(windower.ffxi.get_items() or {}) do
        if type(items) == 'table' then
            for k, it in pairs(items) do
                if type(k) == 'number' and type(it) == 'table' and it.id and it.id > 0 then
                    have[it.id] = (have[it.id] or 0) + (it.count or 1)
                end
            end
        end
    end
    G.cr.have = have
end

function G.cr_item(id) return res.items[id] and res.items[id].en or ('item ' .. id) end

function G.cr_can(r)
    local need = {}
    for _, id in ipairs(r.i) do need[id] = (need[id] or 0) + 1 end
    need[r.x] = (need[r.x] or 0) + 1
    for id, n in pairs(need) do if (G.cr.have[id] or 0) < n then return false end end
    return true
end

G.lw_new({
    name = 'craft', title = 'Crafting Log', pos = 'craftwin', rows = 18,
    tabs = {'WW', 'SMT', 'GSM', 'CLT', 'LTH', 'BON', 'ALC', 'CUL'},
    on_open = function(w) G.cr_count() end,
    lines = function(w)
        local L = {}
        if not G.cr.have then G.cr_count() end
        local ci
        for i, c in ipairs(C.CRAFTS) do if c[1] == w.tab then ci = i end end
        local f = w.filter and w.filter:lower()
        for idx, r in ipairs(G.cr_data()) do
            if (f and r.n:lower():find(f, 1, true)) or (not f and r.main == ci) then
                local can = G.cr_can(r)
                local tag = f and (C.CRAFTS[r.main][1] .. ' ') or ''
                local q = r.q > 1 and (' x' .. r.q) or ''
                L[#L + 1] = {text = string.format('%s%-3d %s%s%s', tag, r.lv, r.n, q, can and '  +' or ''), ri = idx}
                if w.sel == idx then
                    L[#L + 1] = {text = string.format('    %-28s 1  have %d', G.cr_item(r.x):sub(1, 28), G.cr.have[r.x] or 0), dim = true, ri = idx}
                    local cnt, order = {}, {}
                    for _, id in ipairs(r.i) do
                        if not cnt[id] then order[#order + 1] = id end
                        cnt[id] = (cnt[id] or 0) + 1
                    end
                    for _, id in ipairs(order) do
                        L[#L + 1] = {text = string.format('    %-28s %d  have %d', G.cr_item(id):sub(1, 28), cnt[id], G.cr.have[id] or 0),
                                     dim = (G.cr.have[id] or 0) >= cnt[id], ri = idx}
                    end
                    local sub = {}
                    for i = 1, 8 do
                        if i ~= r.main and (r.l[i] or 0) > 0 then sub[#sub + 1] = C.CRAFTS[i][1] .. ' ' .. r.l[i] end
                    end
                    if #sub > 0 then L[#L + 1] = {text = '    Also needs ' .. table.concat(sub, ', '), dim = true, ri = idx} end
                    if r.k then
                        local ki = res.key_items[r.k]
                        L[#L + 1] = {text = '    Needs ' .. (ki and ki.en or 'a key item'), dim = true, ri = idx}
                    end
                end
            end
        end
        if #L == 0 then L[#L + 1] = {text = f and ('Nothing matches "' .. w.filter .. '".') or 'No recipes found.', dim = true} end
        return L
    end,
    click = function(w, ln, right)
        if right then w.filter = nil w.sel = nil w.scroll = 0 return end
        if ln.ri then w.sel = (w.sel ~= ln.ri) and ln.ri or nil end
    end,
    hint = function(w)
        if w.filter then return 'Search: ' .. w.filter .. '  (right-click to clear)\n+ = you have everything for it.' end
        local p = windower.ffxi.get_player() or {}
        local name, skill
        for _, c in ipairs(C.CRAFTS) do
            if c[1] == w.tab then
                name = c[2]
                local sk = p.skills and p.skills[c[3]]
                skill = type(sk) == 'table' and sk.level or sk
            end
        end
        return (name or '') .. (skill and ('  -  your skill ' .. tostring(skill)) or '') ..
            '\n+ = you have everything. //hy craft <text> searches.'
    end,
})

---------------------------------------------------------------- Emotes window
C.EMOTES = {'amazed', 'angry', 'blush', 'bow', 'cheer', 'clap', 'comfort', 'cry', 'dance', 'dance1', 'dance2',
            'dance3', 'dance4', 'doubt', 'doze', 'farewell', 'fume', 'goodbye', 'grin', 'hurray', 'jump', 'joy',
            'kneel', 'laugh', 'muted', 'no', 'nod', 'panic', 'point', 'poke', 'praise', 'psych', 'salute',
            'shocked', 'sigh', 'sit', 'sitchair', 'slap', 'smile', 'stagger', 'stare', 'sulk', 'surprised',
            'think', 'toss', 'upset', 'wave', 'welcome', 'yes'}
G.lw_new({
    name = 'emotes', title = 'Emotes', pos = 'emoteswin', rows = 18, icons = true,
    lines = function(w)
        local L = {}
        local icon = windower.file_exists(C.ICON_DIR .. 'custom/emote.png') and (C.ICON_DIR .. 'custom/emote.png')
                     or (C.ICON_DIR .. 'emote.png')
        for _, e in ipairs(C.EMOTES) do
            L[#L + 1] = {text = e:sub(1, 1):upper() .. e:sub(2), cmd = '/' .. e .. ' motion', icon = icon}
        end
        return L
    end,
    click = function(w, ln, right, x, y)
        if not ln.cmd then return end
        if right then
            windower.send_command('input ' .. ln.cmd:gsub(' motion$', ''))   -- right-click: with the chat text
        else
            -- press: drag to a hotbar, or a plain click does the emote (on release)
            G.inv.press = {e = {name = ln.text}, x = x, y = y, moved = false,
                           slot = {label = ln.text:sub(1, 8), cmd = ln.cmd},
                           click = function() windower.send_command('input ' .. ln.cmd) end}
        end
    end,
    hint = function() return 'Click: emote (no chat text). Right-click: with\ntext. Drag one onto a hotbar slot.' end,
})

---------------------------------------------------------------- pull countdown
function G.count_start(n, party)
    n = math.max(3, math.min(30, tonumber(n) or 10))
    G.count = {left = n, next = os.clock()}
    if party then windower.send_command('input /p Pull in ' .. n .. ' seconds!') end
    G.count.party = party
end

function G.count_tick()
    local c = G.count
    if not c or os.clock() < c.next then return end
    if c.left > 0 then
        G.big(tostring(c.left), 1.1, 255, 255, 255)
        c.left = c.left - 1
        c.next = c.next + 1
    else
        G.big('Engage!', 2, 255, 120, 90)
        if c.party then windower.send_command('input /p Engage!') end
        G.count = nil
    end
end

---------------------------------------------------------------- experience bar (like FFXIV's, along the bottom)
G.xp = {exp = nil, need = nil, lp = nil, merits = nil, maxm = nil, cp = nil, jp = nil, lpmode = false}

function G.xp_packet(id, data)
    if id == 0x061 then
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then G.xp.exp, G.xp.need = p['Current EXP'], p['Required EXP'] end
    elseif id == 0x063 then
        local kind = data:byte(5)
        if kind == 0x02 and #data >= 13 then
            G.xp.lp = data:unpack('H', 9)
            local bits = data:unpack('H', 11)
            G.xp.merits = bit.band(bits, 0x7F)
            G.xp.lpmode = bit.band(bits, 0x8000) ~= 0
            G.xp.maxm = data:byte(13)
        elseif kind == 0x05 then
            local p = windower.ffxi.get_player()
            local j = p and p.main_job_id
            local pos = j and (0x0C + j * 6 + 1)
            if pos and #data >= pos + 5 then
                G.xp.cp, G.xp.jp = data:unpack('H', pos), data:unpack('H', pos + 2)
            end
        end
    elseif id == 0x02D then
        -- "gains X experience / limit / capacity points"
        local ok, p = pcall(packets.parse, 'incoming', data)
        local me = windower.ffxi.get_player()
        if ok and p and me and p['Player'] == me.id then
            local m, n = p['Message'], p['Param 1'] or 0
            if (m == 8 or m == 105) and G.xp.exp then G.xp.exp = G.xp.exp + n
            elseif (m == 371 or m == 372) and G.xp.lp then G.xp.lp = G.xp.lp + n
            elseif (m == 718 or m == 735) and G.xp.cp then G.xp.cp = G.xp.cp + n end
        end
    end
    G.xp_draw()
end

function G.xp_create()
    local x = G.xp
    -- thin FFXIV-style bar: dark track, warm fill, text underneath
    x.bg = images.new({pos = {x = 0, y = 0}, size = {width = 400, height = 6},
                       texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    x.bg:color(14, 14, 16) x.bg:alpha(210)
    x.fill = images.new({pos = {x = 0, y = 0}, size = {width = 1, height = 4},
                         texture = {path = C.ICON_DIR .. 'xp_fill.png', fit = false}, draggable = false})
    x.text = new_box('', 0)
    x.text:bg_alpha(0) x.text:size(10) x.text:stroke_width(2) x.text:stroke_alpha(230)
end

-- 1114000 -> "1,114,000"
function G.commas(n)
    local s = tostring(math.floor(n or 0))
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    return (out:gsub('^,', ''))
end

function G.xp_draw()
    local x = G.xp
    if not x.bg then return end
    local p = windower.ffxi.get_player()
    if not visible or not settings.exp_bar or not p then x.bg:hide() x.fill:hide() x.text:hide() return end
    local cur, need, label, fill, extra
    local lv = p.main_job_level or 0
    if lv < 99 then
        cur, need, label, fill = x.exp, x.need, 'EXP', 'xp_fill.png'
    elseif x.lpmode or not x.cp then
        cur, need, label, fill = x.lp, 10000, 'LP', 'xp_fill_lp.png'
        extra = '   Merits ' .. (x.merits or '?') .. '/' .. (x.maxm or '?')
    else
        cur, need, label, fill = x.cp, 30000, 'CP', 'xp_fill_cp.png'
        extra = '   Job Points ' .. (x.jp or '?')
    end
    local W = tonumber(settings.exp_w) or 400
    local px, py = settings.expbar.x, settings.expbar.y
    x.bg:size(W, 6) x.bg:pos(px, py) x.bg:show()
    local job = (p.main_job or '?') .. ' Lv' .. lv
    if p.sub_job and (p.sub_job_level or 0) > 0 then
        job = job .. ' / ' .. p.sub_job .. ' Lv' .. p.sub_job_level
    end
    if cur and need and need > 0 then
        if x.fill_path ~= fill then x.fill_path = fill x.fill:path(C.ICON_DIR .. fill) end
        x.fill:size(math.max(1, math.floor((W - 2) * math.min(1, cur / need))), 4)
        x.fill:pos(px + 1, py + 1) x.fill:show()
        x.text:text(string.format('%s   %s %s/%s%s', job, label, G.commas(cur), G.commas(need), extra or ''))
    else
        x.fill:hide()
        x.text:text(job .. '   ' .. label .. ' (zone once to load)')
    end
    x.text:pos(px, py + 7) x.text:show()
end

---------------------------------------------------------------- gear sets (Character > Sets)
-- Save what you wear as a set; click a set to put it all on (from your inventory and
-- wardrobes). Drag a set onto a hotbar slot, or use //hy gearset <name>.
C.EQ_SLOT = {main = 0, sub = 1, range = 2, ammo = 3, head = 4, body = 5, hands = 6, legs = 7, feet = 8,
             neck = 9, waist = 10, left_ear = 11, right_ear = 12, left_ring = 13, right_ring = 14, back = 15}
C.EQ_BAGS = {0, 8, 10, 11, 12, 13, 14, 15, 16}   -- inventory and wardrobes 1-8
C.GS_ROWS = 14

function G.gs_list()
    local who = (windower.ffxi.get_player() or {}).name
    if not G.gsets or G.gs_who ~= who then G.gsets = G.fload('gearsets') G.gs_who = who end
    return G.gsets
end

function G.gs_find(name)
    for i, e in ipairs(G.gs_list()) do
        if e.name:lower() == tostring(name):lower() then return e, i end
    end
end

function G.gs_save(name)
    local eq = windower.ffxi.get_items('equipment') or {}
    local gear = {}
    for key in pairs(C.EQ_SLOT) do
        local idx, bag = eq[key], eq[key .. '_bag']
        if idx and idx > 0 and bag then
            local it = windower.ffxi.get_items(bag, idx)
            if it and it.id and it.id > 0 then gear[key] = it.id end
        end
    end
    local p = windower.ffxi.get_player() or {}
    local list = G.gs_list()
    if not name or name == '' then
        local n = 1
        while G.gs_find((p.main_job or 'Set') .. ' ' .. n) do n = n + 1 end
        name = (p.main_job or 'Set') .. ' ' .. n
    end
    local e = G.gs_find(name)
    if e then e.gear = gear else list[#list + 1] = {name = name, job = p.main_job, gear = gear} end
    G.fsave('gearsets', list)
    msg('Saved gear set "' .. name .. '".')
    if G.char.open then G.char_draw() end
end

-- put the set on: find each item in inventory or wardrobes, then one equip-set request
function G.gs_equip(name)
    local e = G.gs_find(name)
    if not e then msg('No gear set named "' .. tostring(name) .. '".') return end
    local bags = {}
    for _, b in ipairs(C.EQ_BAGS) do
        local items = windower.ffxi.get_items(b)
        if items and items.enabled ~= false then bags[#bags + 1] = {id = b, items = items} end
    end
    local used, parts, missing = {}, {}, {}
    for key, id in pairs(e.gear or {}) do
        local found
        for _, b in ipairs(bags) do
            for idx, it in pairs(b.items) do
                if type(idx) == 'number' and type(it) == 'table' and it.id == id and not used[b.id .. ':' .. idx]
                   and (it.status == 0 or it.status == 5) then
                    found = {bag = b.id, idx = idx}
                    break
                end
            end
            if found then break end
        end
        if found then
            used[found.bag .. ':' .. found.idx] = true
            parts[#parts + 1] = string.char(found.idx, C.EQ_SLOT[key], found.bag, 0)
        else
            missing[#missing + 1] = res.items[id] and res.items[id].en or ('item ' .. id)
        end
    end
    if #parts > 0 then
        local body = string.char(#parts, 0, 0, 0) .. table.concat(parts) .. string.rep(string.char(0), (16 - #parts) * 4)
        windower.packets.inject_outgoing(0x051, string.char(0x51, 0x24, 0, 0) .. body)
    end
    if #missing > 0 then msg('Not in inventory or wardrobes: ' .. table.concat(missing, ', ')) end
end

function G.gs_cmd(args)
    local sub = args[1] and args[1]:lower()
    if sub == 'save' then G.gs_save(table.concat(args, ' ', 2))
    elseif sub == 'delete' then
        local _, i = G.gs_find(table.concat(args, ' ', 2))
        if i then table.remove(G.gs_list(), i) G.fsave('gearsets', G.gs_list()) msg('Deleted.') end
    elseif sub then G.gs_equip(table.concat(args, ' '))
    else
        G.char.tab = 'Sets'
        G.char_open(true)
    end
end

-- Sets tab of the Character window
function G.gs_draw(x, y)
    local v = G.char
    local list = G.gs_list()
    v.gs_save:pos(x, y + 66) v.gs_save:show()
    for i = 1, C.GS_ROWS do
        local e = list[i]
        local r = v.gs_rows[i]
        if e then
            local n = 0
            for _ in pairs(e.gear or {}) do n = n + 1 end
            r:text(string.format(' %-28s %2d pieces ', e.name:sub(1, 28), n))
            r:pos(x, y + 100 + (i - 1) * 24) r:show()
        else
            r:hide()
        end
    end
    v.body:text(#list == 0 and 'Put on your gear, then press Save.' or
        'Click: wear it. Right-click: delete.\nDrag onto a hotbar slot to keep it there.')
    v.body:pos(x, y + 100 + C.GS_ROWS * 24 + 6)
    v.body:show()
end

function G.gs_hide()
    local v = G.char
    if not v.gs_save then return end
    v.gs_save:hide()
    for _, r in ipairs(v.gs_rows) do r:hide() end
end

function G.gs_mouse(type, x, y)
    local v = G.char
    if v.tab ~= 'Sets' then return false end
    if type == 1 and v.gs_save:hover(x, y) then G.gs_save() return true end
    local list = G.gs_list()
    for i = 1, C.GS_ROWS do
        local e = list[i]
        if e and v.gs_rows[i]:visible() and v.gs_rows[i]:hover(x, y) then
            if type == 4 then
                table.remove(list, i)
                G.fsave('gearsets', list)
                G.char_draw()
            else
                G.inv.press = {e = {name = e.name}, x = x, y = y, moved = false,
                               slot = {label = e.name:sub(1, 8), cmd = '//hy gearset ' .. e.name},
                               click = function() G.gs_equip(e.name) end}
            end
            return true
        end
    end
    return false
end

---------------------------------------------------------------- HUD layouts
-- Save where every box sits; switch between saved layouts (for example solo / party).
function G.ly_positions()
    local out = {}
    for k, v in pairs(settings) do
        if type(v) == 'table' and tonumber(v.x) and tonumber(v.y) then
            out[k] = {x = tonumber(v.x), y = tonumber(v.y)}
            if v.own ~= nil then out[k].own = v.own end
        end
    end
    return out
end

function G.ly_cmd(args)
    local sub = args[1] and args[1]:lower()
    local all = G.fload('layouts')
    local name = table.concat(args, ' ', 2)
    if sub == 'save' then
        if name == '' then
            local n = 1
            while all['Layout ' .. n] do n = n + 1 end
            name = 'Layout ' .. n
        end
        all[name] = G.ly_positions()
        G.fsave('layouts', all)
        settings.layout = name config.save(settings)
        msg('Saved layout "' .. name .. '".')
    elseif sub == 'delete' then
        if all[name] then all[name] = nil G.fsave('layouts', all) msg('Deleted "' .. name .. '".') end
    elseif sub == 'next' or (sub and all[table.concat(args, ' ')]) then
        local want = sub ~= 'next' and table.concat(args, ' ')
        if not want then
            local names = {}
            for k in pairs(all) do names[#names + 1] = k end
            table.sort(names)
            if #names == 0 then msg('No layouts yet. //hy layout save <name>') return end
            want = names[1]
            for i, k in ipairs(names) do if k == settings.layout then want = names[i % #names + 1] end end
        end
        for k, pos in pairs(all[want]) do
            if type(settings[k]) == 'table' then
                settings[k].x, settings[k].y = pos.x, pos.y
                if pos.own ~= nil then settings[k].own = pos.own end
            end
        end
        settings.layout = want
        config.save(settings)
        msg('Layout "' .. want .. '"...')
        windower.send_command('lua r hydaelyn')
    else
        local names = {}
        for k in pairs(all) do names[#names + 1] = k end
        table.sort(names)
        msg('Layouts: ' .. (#names > 0 and table.concat(names, ', ') or 'none') ..
            '.  //hy layout save <name> | //hy layout <name> | //hy layout next | //hy layout delete <name>')
    end
end

---------------------------------------------------------------- your status (buffs with timers)
-- Your own buffs on one row and debuffs (red border) on the next, with time left
-- under each. Times come from the game (packet 0x063, type 9). Right-click a buff
-- to remove it, like FFXIV.
C.MS_MAX = 32
-- status ids that count as bad for you (red row)
C.BAD = {}
for _, r in ipairs({{0, 31}, {128, 149}, {155, 159}, {167, 168}, {174, 177}, {186, 186}, {189, 189},
                    {192, 194}, {223, 223}, {259, 259}, {261, 261}, {284, 284}, {404, 404}, {540, 540},
                    {557, 567}, {572, 572}}) do
    for id = r[1], r[2] do C.BAD[id] = true end
end
for _, id in ipairs({24, 25, 26, 27}) do C.BAD[id] = nil end   -- these are not ailments

G.ms = {icons = {}, frames = {}, times = {}, shown = {}, ends = {}, paths = {}}

-- buff end times from the game: unix seconds for each slot
function G.ms_packet(data)
    if #data < 0x48 + 32 * 4 then return end
    local start_epoch = 1009810800
    local wrap = 0x100000000 / 60
    local base = start_epoch + math.floor((os.time() - start_epoch) / wrap) * wrap
    local list = {}
    for i = 0, 31 do
        local id = data:unpack('H', 0x08 + i * 2 + 1)
        local t = data:unpack('I', 0x48 + i * 4 + 1)
        if id and id ~= 0xFF and id ~= 0 then
            local ends = (t and t > 0) and (base + t / 60) or nil
            if ends and ends < os.time() - 5 then ends = ends + wrap end
            list[#list + 1] = {id = id, ends = ends}
        end
    end
    G.ms.ends = list
end

function G.ms_create()
    local m = G.ms
    for i = 1, C.MS_MAX do
        m.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = 24, height = 24},
                                 texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        m.frames[i] = images.new({pos = {x = 0, y = 0}, size = {width = 26, height = 26},
                                  texture = {path = C.ICON_DIR .. 'frame_debuff.png', fit = false}, draggable = false})
        local t = new_box('', 0)
        t:bg_alpha(0) t:size(8) t:stroke_width(2) t:stroke_alpha(255)
        m.times[i] = t
    end
    m.handle = new_box('Your status (drag)', 3)
    m.handle:bg_color(C.col('bg')) m.handle:bg_alpha(215) m.handle:color(255, 225, 130)
end

-- what to show: game list (with times) checked against your current buffs
function G.ms_list()
    local p = windower.ffxi.get_player()
    if not p then return {} end
    local have = {}
    for _, id in ipairs(p.buffs or {}) do
        if id ~= 255 then have[id] = (have[id] or 0) + 1 end
    end
    local out = {}
    for _, e in ipairs(G.ms.ends) do
        if (have[e.id] or 0) > 0 then
            have[e.id] = have[e.id] - 1
            out[#out + 1] = e
        end
    end
    for id, n in pairs(have) do
        for _ = 1, n do out[#out + 1] = {id = id} end
    end
    if G.moving and #out == 0 then out = {{id = 33, ends = os.time() + 150}, {id = 43}, {id = 4, ends = os.time() + 20}} end
    return out
end

function G.ms_draw()
    local m = G.ms
    if not m.icons[1] then return end
    local on = settings.my_status and visible
    local list = on and G.ms_list() or {}
    local good, bad = {}, {}
    for _, e in ipairs(list) do
        if C.BAD[e.id] then bad[#bad + 1] = e else good[#good + 1] = e end
    end
    local x0, y0 = settings.mystat.x, settings.mystat.y
    local now = os.time()
    local n = 0
    local function put(e, col, row)
        n = n + 1
        if n > C.MS_MAX then return end
        local path = game_icon('buff', e.id)
        local x, y = x0 + col * 27, y0 + row * 40
        path = path or (C.ICON_DIR .. 'empty.png')
        if m.paths[n] ~= path then m.icons[n]:path(path) m.paths[n] = path end
        m.icons[n]:pos(x, y) m.icons[n]:show()
        if C.BAD[e.id] then m.frames[n]:pos(x - 1, y - 1) m.frames[n]:show() else m.frames[n]:hide() end
        local left = e.ends and (e.ends - now)
        if left and left > 0 and left < 36000 then
            local txt = left >= 3600 and (math.floor(left / 3600) .. 'h')
                     or left >= 60 and (math.floor(left / 60) .. 'm') or tostring(math.floor(left))
            m.times[n]:text(txt)
            m.times[n]:color(left <= 15 and 255 or 255, left <= 15 and 120 or 255, left <= 15 and 120 or 255)
            m.times[n]:pos(x + 3, y + 24) m.times[n]:show()
        else
            m.times[n]:hide()
        end
        m.shown[n] = e
    end
    for i, e in ipairs(good) do put(e, (i - 1) % 16, math.floor((i - 1) / 16)) end
    local brow = math.ceil(#good / 16)
    for i, e in ipairs(bad) do put(e, (i - 1) % 16, brow + math.floor((i - 1) / 16)) end
    for i = n + 1, C.MS_MAX do
        m.icons[i]:hide() m.frames[i]:hide() m.times[i]:hide() m.shown[i] = nil
    end
    if on and G.moving then m.handle:pos(x0, y0 - 22) m.handle:show() else m.handle:hide() end
end

-- index of the icon under the mouse
function G.ms_at(x, y)
    if not settings.my_status then return nil end
    for i = 1, C.MS_MAX do
        if G.ms.shown[i] and G.ms.icons[i]:visible() and G.ms.icons[i]:hover(x, y) then return i end
    end
end

function G.ms_tip(x, y)
    local i = G.ms_at(x, y)
    if not i then return nil end
    local e = G.ms.shown[i]
    local b = res.buffs[e.id]
    local text = b and b.en or ('Status ' .. e.id)
    local left = e.ends and (e.ends - os.time())
    if left and left > 0 then text = text .. string.format('\n%d:%02d left', math.floor(left / 60), left % 60) end
    if not C.BAD[e.id] then text = text .. '\nRight-click to remove' end
    return text
end

-- right-click a buff: ask the game to remove it (same as the Cancel plugin)
function G.ms_cancel(x, y)
    local i = G.ms_at(x, y)
    if not i then return false end
    local e = G.ms.shown[i]
    if C.BAD[e.id] then return true end
    local ok = pcall(function()
        packets.inject(packets.new('outgoing', 0x0F1, {['Buff'] = e.id}))
    end)
    if not ok then msg('Could not remove that buff.') end
    return true
end

---------------------------------------------------------------- pet bar
-- Shows only while you have a pet out: its name and HP, then your pet commands.
C.PB_MAX, C.PB_SIZE, C.PB_STEP = 12, 32, 36

G.pb = {icons = {}, names = {}, rc = {}, acts = {}, paths = {}}

function G.pb_create()
    local b = G.pb
    b.title = new_box('', 2)
    b.title:bg_alpha(0) b.title:size(10) b.title:bold(true) b.title:stroke_width(2) b.title:stroke_alpha(255)
    b.title:color(150, 230, 150)
    b.hpbg = images.new({pos = {x = 0, y = 0}, size = {width = 120, height = 6},
                         texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    b.hpbg:color(15, 15, 22) b.hpbg:alpha(210)
    b.hp = images.new({pos = {x = 0, y = 0}, size = {width = 1, height = 4},
                       texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    b.hp:color(110, 210, 110)
    for i = 1, C.PB_MAX do
        b.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = C.PB_SIZE, height = C.PB_SIZE},
                                 texture = {path = C.ICON_DIR .. 'empty.png', fit = false}, draggable = false})
        local n = new_box('', 0)
        n:bg_alpha(0) n:size(7) n:stroke_width(2) n:stroke_alpha(255)
        b.names[i] = n
        local r = new_box('', 0)
        r:bg_alpha(0) r:size(10) r:bold(true) r:stroke_width(2) r:stroke_alpha(255)
        b.rc[i] = r
    end
end

-- pet commands you know right now
function G.pb_actions()
    local out = {}
    local known = (windower.ffxi.get_abilities() or {}).job_abilities or {}
    for _, id in ipairs(known) do
        local a = res.job_abilities[id]
        if a and a.type == 'PetCommand' then
            local tgt = (a.targets and a.targets.Enemy) and '<t>' or '<me>'
            out[#out + 1] = {name = a.en, recast = a.recast_id, cmd = '/pet "' .. a.en .. '" ' .. tgt}
        end
    end
    table.sort(out, function(p, q) return p.name < q.name end)
    return out
end

function G.pb_draw()
    local b = G.pb
    if not b.title then return end
    local pet = settings.pet_bar and visible and windower.ffxi.get_mob_by_target('pet')
    if not pet and G.moving and settings.pet_bar and visible then pet = {name = 'Pet bar (drag name)', hpp = 80} end
    local acts = pet and G.pb_actions() or {}
    if pet and #acts == 0 and G.moving then acts = {{name = 'Fight', cmd = '/pet "Fight" <t>'}, {name = 'Heel', cmd = '/pet "Heel" <me>'}} end
    if not pet then
        b.title:hide() b.hpbg:hide() b.hp:hide()
        for i = 1, C.PB_MAX do b.icons[i]:hide() b.names[i]:hide() b.rc[i]:hide() end
        b.acts = {}
        return
    end
    local x, y = settings.petbar.x, settings.petbar.y
    b.title:text(pet.name or 'Pet') b.title:pos(x, y) b.title:show()
    local hpp = pet.hpp or 0
    b.hpbg:pos(x, y + 18) b.hpbg:show()
    b.hp:size(math.max(1, math.floor(118 * hpp / 100)), 4) b.hp:pos(x + 1, y + 19) b.hp:show()
    if hpp > 50 then b.hp:color(110, 210, 110) elseif hpp > 25 then b.hp:color(235, 200, 80) else b.hp:color(230, 80, 80) end
    local recasts = windower.ffxi.get_ability_recasts() or {}
    b.acts = acts
    for i = 1, C.PB_MAX do
        local a = acts[i]
        if a then
            local ix = x + (i - 1) * C.PB_STEP
            local iy = y + 28
            local path = icon_for({cmd = a.cmd})
            if b.paths[i] ~= path then b.icons[i]:path(path) b.paths[i] = path end
            b.icons[i]:pos(ix, iy)
            local left = a.recast and recasts[a.recast] or 0
            b.icons[i]:alpha(left > 0 and 110 or 255)
            b.icons[i]:show()
            b.names[i]:text(a.name:sub(1, 7)) b.names[i]:pos(ix, iy + C.PB_SIZE) b.names[i]:show()
            if left > 0 then
                b.rc[i]:text(left >= 60 and (math.floor(left / 60) .. 'm') or tostring(math.ceil(left)))
                b.rc[i]:pos(ix + 6, iy + 8) b.rc[i]:show()
            else
                b.rc[i]:hide()
            end
        else
            b.icons[i]:hide() b.names[i]:hide() b.rc[i]:hide()
        end
    end
end

function G.pb_at(x, y)
    for i, a in ipairs(G.pb.acts) do
        if G.pb.icons[i]:visible() and G.pb.icons[i]:hover(x, y) then return i, a end
    end
end

function G.pb_tip(x, y)
    local _, a = G.pb_at(x, y)
    return a and (a.name .. '\nPet command') or nil
end

-- click a command: use it; drag it: put it on a hotbar
function G.pb_press(x, y)
    if G.pb.title:visible() and G.pb.title:hover(x, y) and (G.moving or not settings.locked) then return 'move' end
    local _, a = G.pb_at(x, y)
    if not a then return false end
    G.inv.press = {e = {name = a.name}, x = x, y = y, moved = false,
                   slot = {label = a.name:sub(1, 8), cmd = a.cmd},
                   click = function() C.run(a.cmd) end}
    return true
end

---------------------------------------------------------------- menu bar (like FFXIV's main menu)
-- A row of buttons that open Hydaelyn's windows. Click to open, hover for the name
-- and key, drag a button onto a hotbar slot to keep it there.
C.MENU = {
    {name = 'Character',   short = 'Char',     icon = 'character', cmd = '//hy char',     src = 'character'},
    {name = 'Journal',     short = 'Journal',  icon = 'journal',   cmd = '//hy journal',  src = 'journal'},
    {name = 'Item Search', short = 'Items',    icon = 'items',     cmd = '//hy items',    src = 'items'},
    {name = 'Mounts',      short = 'Mounts',   icon = 'mounts',    cmd = '//hy mount',    src = 'mounts'},
    {name = 'My Map',      short = 'Map',      icon = 'map',       cmd = '//hy map',      src = 'map'},
    {name = 'Timers',      short = 'Timers',   icon = 'timers',    cmd = '//hy timers',   src = 'timers'},
    {name = 'Currency',    short = 'Currency', icon = 'currency',  cmd = '//hy currency', src = 'currency'},
    {name = 'Emotes',      short = 'Emotes',   icon = 'emotes',    cmd = '//hy emotes',   src = 'emotes'},
    {name = 'Crafting Log', short = 'Crafting', icon = 'crafting', cmd = '//hy craft',    src = 'crafting'},
    {name = 'Teleport',    short = 'Teleport', icon = 'teleport',  cmd = '//hy teleport', src = 'teleport'},
    {name = 'Places',      short = 'Places',   icon = 'places',    cmd = '//hy places',   src = 'places'},
    {name = 'Editor',      short = 'Editor',   icon = 'editor',    cmd = '//hy edit',     src = 'editor'},
    {name = 'Options',     short = 'Options',  icon = 'options',   cmd = '//hy options',  src = 'options'},
}
C.MENU_ICON = {}
for _, m in ipairs(C.MENU) do C.MENU_ICON[m.cmd] = m.icon end
C.MB_SIZE, C.MB_STEP = 26, 32

G.mb = {icons = {}, hover = nil}

function G.mb_create()
    local mb = G.mb
    mb.bg = images.new({pos = {x = 0, y = 0}, size = {width = 10, height = 34},
                        texture = {path = C.ICON_DIR .. 'white.png', fit = false}, draggable = false})
    mb.bg:color(C.col('bg')) mb.bg:alpha(200)
    for i, m in ipairs(C.MENU) do
        mb.icons[i] = images.new({pos = {x = 0, y = 0}, size = {width = C.MB_SIZE, height = C.MB_SIZE},
                                  texture = {path = C.ICON_DIR .. 'menu/' .. m.icon .. '.png', fit = false},
                                  draggable = false})
    end
    mb.grip = new_box('::', 3)
    mb.grip:color(180, 180, 180)
    mb.tip = new_box('', 5)
    mb.tip:bg_color(C.col('bg')) mb.tip:bg_alpha(230)
    mb.tip:stroke_width(1) mb.tip:stroke_alpha(200)
    LAYER.owner[mb.tip] = 'top'
    G.mb_draw()
end

function G.mb_draw()
    local mb = G.mb
    if not mb.bg then return end
    local on = settings.menu_bar and visible
    if not on then
        mb.bg:hide() mb.grip:hide() mb.tip:hide()
        for _, ic in ipairs(mb.icons) do ic:hide() end
        return
    end
    local x, y = settings.menubar.x, settings.menubar.y
    mb.bg:pos(x - 4, y - 4)
    mb.bg:size(#C.MENU * C.MB_STEP + 2, C.MB_SIZE + 8)
    mb.bg:show()
    for i, ic in ipairs(mb.icons) do
        ic:pos(x + (i - 1) * C.MB_STEP, y)
        ic:alpha(mb.hover == i and 255 or 200)
        ic:show()
    end
    mb.grip:pos(x - 22, y + 4)
    if settings.locked and not G.moving then mb.grip:hide() else mb.grip:show() end
end

-- which button is under the mouse
function G.mb_at(x, y)
    if not (settings.menu_bar and visible and G.mb.bg) then return nil end
    local bx, by = settings.menubar.x, settings.menubar.y
    if y < by or y > by + C.MB_SIZE then return nil end
    local i = math.floor((x - bx) / C.MB_STEP) + 1
    if i < 1 or i > #C.MENU or (x - bx) - (i - 1) * C.MB_STEP > C.MB_SIZE then return nil end
    return i
end

-- every tick: hover light + name and key
function G.mb_tick()
    local mb = G.mb
    if not mb.bg then return end
    local i = (C.mx and G.mb_at(C.mx, C.my)) or nil
    if i ~= mb.hover then
        mb.hover = i
        G.mb_draw()
        if i then
            local m = C.MENU[i]
            local ks = keys_for(m.src)
            mb.tip:text(m.name .. (ks[1] and ('  [' .. pretty_key(ks[1]) .. ']') or ''))
            mb.tip:pos(settings.menubar.x + (i - 1) * C.MB_STEP, settings.menubar.y - 30)
            mb.tip:show()
        else
            mb.tip:hide()
        end
    end
end

-- mouse down on the bar: click opens, drag puts it on a hotbar; :: grip moves the bar
function G.mb_press(x, y)
    if not (settings.menu_bar and visible and G.mb.bg) then return false end
    if G.mb.grip:visible() and G.mb.grip:hover(x, y) then
        return 'move'
    end
    local i = G.mb_at(x, y)
    if not i then return false end
    local m = C.MENU[i]
    G.inv.press = {e = {name = m.name}, x = x, y = y, moved = false,
                   slot = {label = m.short, cmd = m.cmd},
                   click = function() windower.send_command(m.cmd:sub(3)) end}
    return true
end

---------------------------------------------------------------- help (?) buttons
-- Every window has a ? next to its X. Click it for a short guide beside the window.
C.WIN_HELP = {
    editor = {
        'Editor',
        'Pick a tab, then drag an action onto a hotbar slot.',
        'Click an action, then click a slot, also works.',
        'Drag slots onto each other to swap them.',
        'Right-click a slot to clear it.',
        '< > picks which bar you are editing (shown in row 1).',
        'Search: click the box and type. Right-click it to clear.',
        'Macro On: actions dropped on a filled slot run after it.',
        'Hover anything for MP, recast and which jobs use it.',
    },
    options = {
        'Options',
        'Keys: click an action, then press its new key.',
        '      Right-click an action to remove its key.',
        'Bars: how many rows show and which bar each shows.',
        'Targeting: how Tab picks enemies.',
        'Extras: turn boxes on or off, and the Look.',
        'Click a setting to change it.',
        'Move boxes (Extras) shows every box so you can drag it.',
    },
    items = {
        'Item Search',
        'Type in the box to find an item in every bag.',
        'Tabs filter by where it is.',
        'Click an item to see how many are in each bag.',
        'Drag an item onto a hotbar slot to keep it there.',
        'The bottom shows free space (! = 5 or fewer left).',
        'Mog House bags fill after you enter it once per login.',
    },
    char = {
        'Character',
        'Gear: hover a slot for the item and where it is kept.',
        'Stats: your stats with the bonus from gear.',
        'Jobs: every job level (> main, + support).',
        'Sets: Save what you wear, click a set to wear it.',
        '      Drag a set onto a hotbar slot.',
        'Stats fill in after you zone once.',
    },
    mount = {
        'Mounts',
        'Click a mount to ride it.',
        'Drag a mount, Random or Dismount onto a hotbar slot.',
        'Random rides one of your mounts at random.',
        'Pictures: icons/custom/<Mount>.png',
    },
    journal = {
        'Journal',
        'Story: your current mission in each storyline.',
        'Quests: quests in progress. Click an area to fold it.',
        'Click a quest to see where it starts.',
        '[Find] opens the map with a pin on that spot.',
        'Right-click a quest or mission to track it.',
        'Tracked: right-click removes. //hy track note <text>',
        "'Starts at' is where it begins, not your next step.",
        'Zone once if the lists are empty.',
    },
    timers = {
        'Timers',
        "Times: Vana'diel time and the next daily/weekly reset.",
        'Alarms: //hy alarm 20:00 <text>   (your clock)',
        '        //hy alarm in 10m <text>  (once)',
        '        //hy alarm vana 06:00 <text>',
        'Right-click an alarm to delete it.',
        'Checklist: //hy todo daily <text>, //hy todo weekly <text>',
        '           click to tick, right-click to delete.',
        '           Ticks clear at the daily or weekly reset.',
    },
    currency = {
        'Currency',
        'Gil and every point currency you have.',
        'It asks the game for your points when it opens.',
    },
    teleport = {
        'Teleport',
        'Your warp items and spells, and when each is ready.',
        'Click to use. Rings and capes are put on first,',
        'then used once the game allows it.',
    },
    places = {
        'Places',
        'Content: where things start. Click for the map.',
        'My pins: //hy pin <name> saves where you stand.',
        '         Target an NPC, then //hy pin, to save them.',
        '         Right-click a pin to delete it.',
    },
    craft = {
        'Crafting Log',
        'Tabs: WW Wood, SMT Smith, GSM Gold, CLT Cloth,',
        '      LTH Leather, BON Bone, ALC Alchemy, CUL Cooking.',
        'Recipes are sorted by level. + = you have it all.',
        'Click a recipe for its crystal and ingredients.',
        '//hy craft <text> searches every craft.',
    },
    emotes = {
        'Emotes',
        'Click: do the emote with no chat text.',
        'Right-click: do it with the normal text.',
        'Drag one onto a hotbar slot to keep it.',
    },
}

G.help = {btn = {}, open = nil}

-- called while a window is being built, so its ? is rebuilt (and layered) with it
function G.help_make(name)
    if not C.WIN_HELP[name] then return end
    local b = ffxi_button(new_box(' ? ', 4))
    b:bold(true)
    b:hide()
    G.help.btn[name] = b
end

function G.help_box()
    if not G.help.box then
        G.help.box = new_box('', 8)
        G.help.box:bg_color(C.col('bg')) G.help.box:bg_alpha(240)
        G.help.box:stroke_width(1) G.help.box:stroke_alpha(200)
        LAYER.owner[G.help.box] = 'top'
    end
    return G.help.box
end

-- keep each ? next to its window's X (runs every tick; cheap)
function G.help_place()
    for name, b in pairs(G.help.btn) do
        local w = LAYER.wins[name]
        local pos = settings[LAYER.pos[name]]
        if w and pos and w.is_open() then
            b:pos(pos.x + 324, pos.y - 5)
            if not b:visible() then b:show() end
        elseif b:visible() then
            b:hide()
        end
    end
    -- the guide closes with its window
    local n = G.help.open
    if n and not (LAYER.wins[n] and LAYER.wins[n].is_open()) then
        G.help.open = nil
        if G.help.box then G.help.box:hide() end
    end
    if G.help.open and G.help.box then
        local pos = settings[LAYER.pos[G.help.open]]
        G.help.box:pos(pos.x + 400, pos.y)
    end
end

-- click on a ?: show or hide that window's guide
function G.help_click(x, y)
    for name, b in pairs(G.help.btn) do
        if b:visible() and b:hover(x, y) then
            local box = G.help_box()
            if G.help.open == name then
                G.help.open = nil
                box:hide()
            else
                G.help.open = name
                local L = C.WIN_HELP[name]
                box:text(L[1] .. '\n' .. table.concat(L, '\n', 2))
                G.help_place()
                box:show()
            end
            return true
        end
    end
    return false
end

---------------------------------------------------------------- show / hide
local hide_zone, hide_cut = false, false   -- zoning, cutscene
local ghost = nil                          -- label that follows the mouse while dragging

---------------------------------------------------------------- window layers
-- the window you open or click comes to the front
LAYER.order = {'editor', 'options', 'items', 'char', 'mount', 'journal', 'timers', 'currency', 'emotes', 'craft',
               'teleport', 'places'}   -- last = front
LAYER.objs = {}
LAYER.wins = {
    editor  = {create = create_editor,  show = editor_show,  draw = draw_editor,
               is_open = function() return editor.open end, panel = function() return ed.panel end},
    options = {create = create_options, show = options_show, draw = draw_options,
               is_open = function() return opt.open end, panel = function() return opt.panel end},
    items   = {create = G.inv_create,   show = G.inv_show,   draw = G.inv_draw,
               is_open = function() return G.inv.open end, panel = function() return G.inv.panel end},
    char    = {create = G.char_create,  show = G.char_show,  draw = G.char_draw,
               is_open = function() return G.char.open end, panel = function() return G.char.panel end},
    mount   = {create = G.mnt_create,   show = G.mnt_show,   draw = G.mnt_draw,
               is_open = function() return G.mnt.open end, panel = function() return G.mnt.panel end},
    journal = {create = G.jr_create,    show = G.jr_show,    draw = G.jr_draw,
               is_open = function() return G.jr.open end, panel = function() return G.jr.panel end},
}
for _, n in ipairs({'timers', 'currency', 'emotes', 'craft', 'teleport', 'places'}) do
    local w = G.lw[n]
    LAYER.wins[n] = {create = function() G.lw_create(w) end, show = function(on) G.lw_show(w, on) end,
                     draw = function() G.lw_draw(w) end, is_open = function() return w.open end,
                     panel = function() return w.panel end}
end

-- tooltip and drag label are remade last so they stay above every window
function LAYER.make_tip()
    if tip then tip:destroy() end
    if ghost then ghost:destroy() end
    tip = new_box('', 6)
    tip:bg_color(C.col('bg'))
    tip:bg_alpha(225)
    tip:stroke_width(1)
    tip:stroke_alpha(200)
    ghost = new_box('', 3)
    ghost:color(255, 220, 90)
    LAYER.owner[tip], LAYER.owner[ghost] = 'top', 'top'
end

function LAYER.raise(name)
    local w = LAYER.wins[name]
    if not w or not w.is_open() then return end
    if LAYER.order[#LAYER.order] == name then return end
    for i, n in ipairs(LAYER.order) do if n == name then table.remove(LAYER.order, i) break end end
    LAYER.order[#LAYER.order + 1] = name
    for _, o in ipairs(LAYER.objs[name] or {}) do pcall(o.destroy, o) end
    LAYER.capture = {}
    w.create()
    G.help_make(name)
    LAYER.objs[name], LAYER.capture = LAYER.capture, nil
    for _, o in ipairs(LAYER.objs[name]) do LAYER.owner[o] = name end
    w.show(true)
    w.draw()
    if G.help_place then G.help_place() end
    LAYER.make_tip()
    LAYER.occlude()
end

-- each open window's box on screen (panel = 400x520, drawn 10px up-left of its spot)
LAYER.pos = {editor = 'editor', options = 'options', items = 'items', char = 'charwin', mount = 'mountwin',
             journal = 'journalwin', timers = 'timerswin', currency = 'currencywin', emotes = 'emoteswin',
             craft = 'craftwin', teleport = 'teleportwin', places = 'placeswin'}
function LAYER.occlude()
    local ok, err = pcall(LAYER.occlude_now)
    if not ok and not LAYER.warned then
        LAYER.warned = true
        msg('Window layering problem: ' .. tostring(err) .. ' (please send this line)')
    end
end

function LAYER.occlude_now()
    -- open windows, front first
    local stack = {}
    for i = #LAYER.order, 1, -1 do
        local n = LAYER.order[i]
        if LAYER.wins[n].is_open() and settings[LAYER.pos[n]] then
            local p = settings[LAYER.pos[n]]
            stack[#stack + 1] = {name = n, x1 = p.x - 10, y1 = p.y - 10, x2 = p.x + 390, y2 = p.y + 510}
        end
    end
    for t in pairs(LAYER.all) do
        local own = LAYER.owner[t]
        local covered = false
        if own ~= 'top' and #stack > 0 and (LAYER.want[t] or LAYER.cov[t] or LAYER.tvis(t)) then
            local x, y = t:pos()
            local w, h = t:extents()
            if x and w then
                for _, r in ipairs(stack) do
                    if r.name == own then break end            -- only windows in front of its own
                    if x < r.x2 and x + w > r.x1 and y < r.y2 and y + h > r.y1 then covered = true break end
                end
            end
        end
        if covered and not LAYER.cov[t] then
            if LAYER.tvis(t) then LAYER.want[t] = true end
            LAYER.cov[t] = true
            LAYER.thide(t)
        elseif not covered and LAYER.cov[t] then
            LAYER.cov[t] = nil
            if LAYER.want[t] then LAYER.tshow(t) end
        end
    end
end

-- the open window under the mouse that's in front, or nil
function LAYER.hit_at(x, y)
    for i = #LAYER.order, 1, -1 do
        local w = LAYER.wins[LAYER.order[i]]
        if w.is_open() then
            local p = w.panel()
            if p and p:hover(x, y) then return LAYER.order[i] end
        end
    end
end
function LAYER.ok(name) return LAYER.hit == nil or LAYER.hit == name end

local function show(on)
    visible = on
    if G.mb_draw then G.mb_draw() end
    local n = shown_count()
    for r = 1, C.MAX_ROWS do
        local row = rows[r]
        local vis = on and r <= n
        for i = 1, C.SLOTS do
            if vis then row.slots[i]:show() else row.slots[i]:hide() end
            local iv = vis and settings.icons
            if iv then row.icons[i]:show() row.frames[i]:show() else row.icons[i]:hide() row.frames[i]:hide() end
            if iv and settings.names then row.names[i]:show() else row.names[i]:hide() end
            row.glows[i]:hide()
            row.cds[i]:hide()
            row.counts[i]:hide()
            slot_state[r .. ':' .. i] = nil
        end
        if vis and not settings.locked then row.grip:show() else row.grip:hide() end
    end
    if not on then
        if tip then tip:hide() end
        if ghost then ghost:hide() end
        cast_show(false)
        target_show(false)
        enemies_show(false)
        focus_show(false)
        G.hide_all()
        if editor.open then editor.open = false editor_show(false) end
        if opt.open then options_open(false) end
        if G.inv.open then G.inv_open(false) end
        if G.char.open then G.char_open(false) end
        if G.mnt.open then G.mnt_open(false) end
        if G.jr.open then G.jr_open(false) end
        for _, w in pairs(G.lw) do if w.open then G.lw_open(w, false) end end
        if G.xp.bg then G.xp.bg:hide() G.xp.fill:hide() G.xp.text:hide() end
        if G.bigbox then G.bigbox:hide() end
        if G.jr.trk.title then G.jr.trk.title:hide() G.jr.trk.body:hide() end
        G.rd_hide()
    elseif cast.active then
        cast_show(true)
    end
end

apply_visible = function()
    local info = windower.ffxi.get_info()
    show(info.logged_in and not hide_zone and not hide_cut and not hide_user)
end

---------------------------------------------------------------- mouse helpers
local function slot_hover(r, i, x, y)
    if settings.icons then return rows[r].icons[i]:hover(x, y) end
    return rows[r].slots[i]:hover(x, y)
end

local function slot_at(x, y)
    for r = 1, shown_count() do
        for i = 1, C.SLOTS do
            if slot_hover(r, i, x, y) then return r, i end
        end
    end
end

local function swap(b1, i1, b2, i2)
    ensure_bar(b1) ensure_bar(b2)
    bars[b1][i1], bars[b2][i2] = bars[b2][i2], bars[b1][i1]
    save_bars()
    refresh()
end

local function update_tip(x, y)
    -- hovering an action in the editor list
    if editor.open and (not LAYER.hit_at or LAYER.hit_at(x, y) == 'editor') then
        local idx = shown_list()
        for row = 1, C.ROWS do
            if ed.rows[row]:hover(x, y) or ed.icons[row]:hover(x, y) then
                local e = editor.list[idx[editor.scroll + row] or -1]
                local text = e and tooltip_text({cmd = e.cmd, label = e.label})
                if text and text ~= '' then
                    tip:text(text)
                    tip:pos(x + 16, y - 20 - 16 * select(2, text:gsub('\n', '')))
                    tip:show()
                    return
                end
            end
        end
    end
    local r, i = slot_at(x, y)
    if r then
        local text = tooltip_text((bars[row_bar(r)] or {})[i])
        if text and text ~= '' then
            tip:text(text)
            tip:pos(x + 16, y - 20 - 16 * select(2, text:gsub('\n', '')))
            tip:show()
            return
        end
    end
    local stext = status_tip(x, y) or G.char_tip(x, y) or G.ms_tip(x, y) or G.pb_tip(x, y)
    if stext then
        tip:text(stext)
        tip:pos(x + 16, y - 36)
        tip:show()
        return
    end
    tip:hide()
end

---------------------------------------------------------------- mouse
local swallow_up = false
local drag = nil        -- moving a row or the cast bar
local press = nil       -- pressed a hotbar slot in the editor
local list_press = nil  -- pressed an action in the editor list

windower.register_event('mouse', function(type, x, y, delta, blocked)
    C.mx, C.my = x, y
    if not visible then return end

    -- dragging an item from Item Search onto a hotbar slot
    if G.inv.press then
        local ip = G.inv.press
        if type == 0 then
            if math.abs(x - ip.x) > 6 or math.abs(y - ip.y) > 6 then ip.moved = true end
            if ip.moved then
                ghost:text(ip.e.name)
                ghost:pos(x + 12, y + 12)
                ghost:show()
            end
            return true
        elseif type == 2 then
            G.inv.press = nil
            ghost:hide()
            swallow_up = false
            if not ip.moved and ip.click then ip.click() end
            if ip.moved then
                local hr, hi = slot_at(x, y)
                if hr then
                    local sl = ip.slot or G.inv_slot(ip.e)
                    assign(row_bar(hr), hi, {label = sl.label, cmd = sl.cmd})
                    msg(ip.e.name .. ' -> row ' .. hr .. ' slot ' .. hi)
                end
            end
            return true
        end
    end

    -- moving a bar or the cast bar by its grip
    if drag then
        if type == 0 then
            if drag.kind == 'row' then
                local p = bar_pos(drag.row)
                p.x, p.y = x - drag.dx, y - drag.dy
                draw_row(drag.row)
            elseif drag.kind == 'target' then
                settings.tgt.x, settings.tgt.y = x - drag.dx, y - drag.dy
                target_place()
            elseif drag.kind == 'editor' then
                settings.editor.x, settings.editor.y = x - drag.dx, y - drag.dy
                draw_editor()
            elseif drag.kind == 'lw' then
                local key = drag.win.spec.pos
                settings[key].x, settings[key].y = x - drag.dx, y - drag.dy
                G.lw_draw(drag.win)
            elseif drag.kind == 'petbar' then
                settings.petbar.x, settings.petbar.y = x - drag.dx, y - drag.dy
                G.pb_draw()
            elseif drag.kind == 'mystat' then
                settings.mystat.x, settings.mystat.y = x - drag.dx, y - drag.dy
                G.ms_draw()
            elseif drag.kind == 'menubar' then
                settings.menubar.x, settings.menubar.y = x - drag.dx, y - drag.dy
                G.mb_draw()
            elseif drag.kind == 'xp' then
                settings.expbar.x, settings.expbar.y = x - drag.dx, y - drag.dy
                G.xp_draw()
            elseif drag.kind == 'journal' then
                settings.journalwin.x, settings.journalwin.y = x - drag.dx, y - drag.dy
                G.jr_draw()
            elseif drag.kind == 'radar' then
                settings.radar.x, settings.radar.y = x - drag.dx, y - drag.dy
                G.rd_draw()
            elseif drag.kind == 'tracker' then
                settings.tracker.x, settings.tracker.y = x - drag.dx, y - drag.dy
                G.jr_trk_draw()
            elseif drag.kind == 'mount' then
                settings.mountwin.x, settings.mountwin.y = x - drag.dx, y - drag.dy
                G.mnt_draw()
            elseif drag.kind == 'char' then
                settings.charwin.x, settings.charwin.y = x - drag.dx, y - drag.dy
                G.char_draw()
            elseif drag.kind == 'items' then
                settings.items.x, settings.items.y = x - drag.dx, y - drag.dy
                G.inv_draw()
            elseif drag.kind == 'options' then
                settings.options.x, settings.options.y = x - drag.dx, y - drag.dy
                draw_options()
            elseif drag.kind == 'enemy' then
                settings.enemy.x, settings.enemy.y = x - drag.dx, y - drag.dy
                update_enemies()
            elseif drag.kind == 'focus' then
                settings.focus.x, settings.focus.y = x - drag.dx, y - drag.dy
                update_focus()
            elseif drag.kind == 'gauge' then
                settings.gauge.x, settings.gauge.y = x - drag.dx, y - drag.dy
                G.update_gauge()
            elseif drag.kind == 'effects' then
                settings.effects.x, settings.effects.y = x - drag.dx, y - drag.dy
                settings.effects.own = true
                update_target()
            elseif drag.kind == 'cdlist' then
                settings.cdlist.x, settings.cdlist.y = x - drag.dx, y - drag.dy
                G.update_cd()
            else
                settings.cast.x, settings.cast.y = x - drag.dx, y - drag.dy
                cast_place()
            end
            LAYER.occlude()   -- keep hidden text in step while a window moves
            return true
        elseif type == 2 then
            drag = nil
            config.save(settings)
            LAYER.occlude()
            return true
        end
    end

    -- dragging a slot or a list action in the editor
    if press or list_press then
        local src = press or list_press
        if type == 0 then
            if math.abs(x - src.x) > 6 or math.abs(y - src.y) > 6 then src.moved = true end
            if src.moved and src.label and src.label ~= '' then
                ghost:text(src.label)
                ghost:pos(x + 12, y + 12)
                ghost:show()
            end
            return true
        elseif type == 2 then
            ghost:hide()
            local hr, hi = slot_at(x, y)
            if press then
                local p = press
                press = nil
                if hr then
                    local hb = row_bar(hr)
                    if p.moved and (hb ~= p.b or hi ~= p.i) then
                        swap(p.b, p.i, hb, hi)
                    elseif not p.moved and editor.selected then
                        assign(hb, hi, editor.list[editor.selected])
                    end
                end
            else
                local lp = list_press
                list_press = nil
                local e = editor.list[lp.li]
                if hr then
                    assign(row_bar(hr), hi, e)
                elseif not lp.moved and e and e.kind == 'Trust' then
                    -- clicking a trust calls it
                    windower.send_command('input ' .. e.cmd)
                end
            end
            return true
        end
    end

    if blocked then return end
    if type == 0 then update_tip(x, y) return end

    -- which window is in front under the mouse; clicking one brings it forward
    LAYER.hit = nil
    if type == 1 or type == 4 or type == 10 then
        LAYER.hit = LAYER.hit_at(x, y)
        if LAYER.hit and type ~= 10 then LAYER.raise(LAYER.hit) end
    end

    -- Ctrl + mouse wheel over the Find map makes it bigger or smaller
    if type == 10 and ctrl and not LAYER.hit and G.rd.target and G.rd.map and G.rd.map:visible() and G.rd.map:hover(x, y) then
        local n = (tonumber(settings.map_size) or 300) + (delta > 0 and 40 or -40)
        settings.map_size = math.max(200, math.min(900, n))
        G.rd_draw()
        if not G.rd.save_soon then
            G.rd.save_soon = true
            coroutine.schedule(function() G.rd.save_soon = nil config.save(settings) end, 1)
        end
        return true
    end
    if type == 1 and G.help_click(x, y) then swallow_up = true return true end
    if type == 1 then
        local pp = G.pb_press(x, y)
        if pp == 'move' then
            drag = {kind = 'petbar', dx = x - settings.petbar.x, dy = y - settings.petbar.y}
            return true
        elseif pp then
            swallow_up = true
            return true
        end
        if G.moving and G.ms.handle:visible() and G.ms.handle:hover(x, y) then
            drag = {kind = 'mystat', dx = x - settings.mystat.x, dy = y - settings.mystat.y}
            return true
        end
        local mp = G.mb_press(x, y)
        if mp == 'move' then
            drag = {kind = 'menubar', dx = x - settings.menubar.x, dy = y - settings.menubar.y}
            return true
        elseif mp then
            swallow_up = true
            return true
        end
    end
    if not LAYER.hit and G.rd.target and G.rd.title and not G.rd.sample and
       ((type == 1 and G.rd.close:hover(x, y)) or (type == 4 and G.rd.title:hover(x, y))) then
        G.rd_set(nil) swallow_up = true return true
    end

    -- clicking outside the search box stops typing
    if typing and (type == 1 or type == 4) then
        local box = (typing == 'editor') and ed.search or (typing == 'items' and G.inv.search) or opt.search
        if not box:hover(x, y) then
            typing = nil
            if editor.open then draw_editor() end
            if opt.open then draw_options() end
            G.inv_draw()
        end
    end

    -- drag the editor or options window by its title bar
    if type == 1 then
        for n, w in pairs(G.lw) do
            if LAYER.ok(n) and w.open and w.title:hover(x, y) and not w.close:hover(x, y) then
                drag = {kind = 'lw', win = w, dx = x - settings[w.spec.pos].x, dy = y - settings[w.spec.pos].y}
                return true
            end
        end
        if settings.exp_bar and G.xp.text and G.xp.text:visible() and G.xp.text:hover(x, y) and (not settings.locked or G.moving) then
            drag = {kind = 'xp', dx = x - settings.expbar.x, dy = y - settings.expbar.y}
            return true
        end
        if LAYER.ok('journal') and G.jr.open and G.jr.title:hover(x, y) and not G.jr.close:hover(x, y) then
            drag = {kind = 'journal', dx = x - settings.journalwin.x, dy = y - settings.journalwin.y}
            return true
        end
        if not LAYER.hit and G.rd.target and G.rd.title and G.rd.title:hover(x, y) then
            drag = {kind = 'radar', dx = x - settings.radar.x, dy = y - settings.radar.y}
            return true
        end
        if not LAYER.hit and settings.quest_tracker and G.jr.trk.title and G.jr.trk.title:visible()
           and G.jr.trk.title:hover(x, y) and (not settings.locked or G.moving) then
            drag = {kind = 'tracker', dx = x - settings.tracker.x, dy = y - settings.tracker.y}
            return true
        end
        if LAYER.ok('mount') and G.mnt.open and G.mnt.title:hover(x, y) and not G.mnt.close:hover(x, y) then
            drag = {kind = 'mount', dx = x - settings.mountwin.x, dy = y - settings.mountwin.y}
            return true
        end
        if LAYER.ok('char') and G.char.open and G.char.title:hover(x, y) and not G.char.close:hover(x, y) then
            drag = {kind = 'char', dx = x - settings.charwin.x, dy = y - settings.charwin.y}
            return true
        end
        if LAYER.ok('items') and G.inv.open and G.inv.title:hover(x, y) and not G.inv.close:hover(x, y) then
            drag = {kind = 'items', dx = x - settings.items.x, dy = y - settings.items.y}
            return true
        end
        if LAYER.ok('options') and opt.open and opt.title:hover(x, y) and not opt.close:hover(x, y) then
            drag = {kind = 'options', dx = x - settings.options.x, dy = y - settings.options.y}
            return true
        end
        if LAYER.ok('editor') and editor.open and ed.title:hover(x, y) and not ed.close:hover(x, y) then
            drag = {kind = 'editor', dx = x - settings.editor.x, dy = y - settings.editor.y}
            return true
        end
    end

    -- item search, then the options window, get first go at clicks inside them
    for n, w in pairs(G.lw) do
        if LAYER.ok(n) and G.lw_mouse(w, type, x, y, delta) then
            if (type == 1 or type == 4) and not G.inv.press then swallow_up = true end
            return true
        end
    end
    if LAYER.ok('journal') and G.jr_mouse(type, x, y, delta) then
        if type == 1 or type == 4 then swallow_up = true end
        return true
    end
    if LAYER.ok('mount') and G.mnt_mouse(type, x, y, delta) then
        if (type == 1 or type == 4) and not G.inv.press then swallow_up = true end
        return true
    end
    if LAYER.ok('char') and G.char_mouse(type, x, y, delta) then
        if type == 1 or type == 4 then swallow_up = true end
        return true
    end
    if LAYER.ok('items') and G.inv_mouse(type, x, y, delta) then
        if type == 1 or type == 4 then swallow_up = true end
        return true
    end
    if LAYER.ok('options') and options_mouse(type, x, y, delta) then
        if type == 1 or type == 4 then swallow_up = true end
        return true
    end

    -- mouse wheel scrolls the editor list
    if type == 10 and editor.open then
        for _, b in ipairs(ed.rows) do
            if b:hover(x, y) then
                editor.scroll = editor.scroll + (delta > 0 and -3 or 3)
                draw_editor()
                return true
            end
        end
        return
    end

    if (type == 2 or type == 5) and swallow_up then
        swallow_up = false
        return true
    end

    if type ~= 1 and type ~= 4 then return end
    local right = type == 4

    -- right-click one of your buffs: remove it
    if right and G.ms_cancel(x, y) then swallow_up = true return true end

    -- right-click the effects handle: put the icons back under the target bar
    if right and G.moving and tgt.ehandle:visible() and tgt.ehandle:hover(x, y) then
        settings.effects.own = false
        config.save(settings)
        update_target()
        return true
    end

    -- drag grips (always allowed in move mode, even with bars locked)
    if not right and G.moving and tgt.ehandle:visible() and tgt.ehandle:hover(x, y) then
        local ex = settings.effects.own and settings.effects.x or settings.tgt.x
        local ey = settings.effects.own and settings.effects.y or (tgt.icon_y - 22)
        drag = {kind = 'effects', dx = x - ex, dy = y - ey}
        return true
    end
    if not right and (not settings.locked or G.moving) then
        for r = 1, shown_count() do
            if rows[r].grip:hover(x, y) then
                local p = bar_pos(r)
                drag = {kind = 'row', row = r, dx = x - p.x, dy = y - p.y}
                return true
            end
        end
        if settings.enemy_list and en.title:hover(x, y) then
            drag = {kind = 'enemy', dx = x - settings.enemy.x, dy = y - settings.enemy.y}
            return true
        end
        if settings.focus_bar and focus_id and fc.grip:hover(x, y) then
            drag = {kind = 'focus', dx = x - settings.focus.x, dy = y - settings.focus.y}
            return true
        end
        if settings.job_gauge and G.gauge.title:visible() and G.gauge.title:hover(x, y) then
            drag = {kind = 'gauge', dx = x - settings.gauge.x, dy = y - settings.gauge.y}
            return true
        end
        if settings.cd_list and G.cd.title:visible() and G.cd.title:hover(x, y) then
            drag = {kind = 'cdlist', dx = x - settings.cdlist.x, dy = y - settings.cdlist.y}
            return true
        end
        if settings.target and tgt.name:hover(x, y) then
            drag = {kind = 'target', dx = x - settings.tgt.x, dy = y - settings.tgt.y}
            return true
        end
        if cast.testing and cast.label:hover(x, y) then
            drag = {kind = 'cast', dx = x - settings.cast.x, dy = y - settings.cast.y}
            return true
        end
    end

    -- enemy list rows and the focus bar target on click
    if not right and enemies_click(x, y) then swallow_up = true return true end
    if not right and focus_id and settings.focus_bar and fc.name:hover(x, y) then
        target_focus()
        swallow_up = true
        return true
    end

    -- hotbar slots
    local hr, hi = slot_at(x, y)
    if hr then
        local b = row_bar(hr)
        if editor.open then
            if right then
                swallow_up = true
                assign(b, hi, nil)
            else
                local sl = (bars[b] or {})[hi]
                press = {b = b, i = hi, x = x, y = y, moved = false, label = sl and sl.label}
            end
        elseif not right then
            swallow_up = true
            use_slot(b, hi)
        else
            swallow_up = true
        end
        tip:hide()
        return true
    end

    if not editor.open or right then return end

    -- editor controls
    for i, c in ipairs(C.CATS) do
        if ed.cats[i]:hover(x, y) then
            editor.cat, editor.scroll = c, 0
            draw_editor() swallow_up = true return true
        end
    end
    if ed.search:hover(x, y) then
        if right then editor.filter = nil editor.scroll = 0 typing = nil else typing = 'editor' end
        draw_editor() swallow_up = true return true
    end
    if ed.macro:hover(x, y) then
        editor.macro = not editor.macro
        if editor.macro then
            msg('Macro on: actions you put on a filled slot are added after it, ' .. settings.macro_wait ..
                's apart. //hy macrowait <sec> changes the wait.')
        end
        draw_editor() swallow_up = true return true
    end
    if ed.prev:hover(x, y) or ed.next:hover(x, y) then
        page(1, ed.next:hover(x, y) and 1 or -1)
        draw_editor() swallow_up = true return true
    end
    if ed.done:hover(x, y) or ed.close:hover(x, y) then
        open_editor(false) swallow_up = true return true
    end
    if ed.up:hover(x, y) then
        editor.scroll = editor.scroll - C.ROWS
        draw_editor() swallow_up = true return true
    end
    if ed.down:hover(x, y) then
        editor.scroll = editor.scroll + C.ROWS
        draw_editor() swallow_up = true return true
    end
    local idx = shown_list()
    for r = 1, C.ROWS do
        if ed.rows[r]:hover(x, y) or ed.icons[r]:hover(x, y) then
            local li = idx[editor.scroll + r]
            if li then
                editor.selected = li
                list_press = {li = li, label = editor.list[li].label, x = x, y = y, moved = false}
            end
            draw_editor()
            return true
        end
    end
end)

---------------------------------------------------------------- keyboard
local function run_action(act)
    if act.kind == 'row' then use_slot(row_base(act.row), act.slot)
    elseif act.kind == 'bar' then use_slot(act.bar, act.slot)
    elseif act.kind == 'target' then cycle_target(act.dir)
    elseif act.kind == 'editor' then
        open_editor(not editor.open)
    elseif act.kind == 'options' then
        options_toggle()
    elseif act.kind == 'focus' then
        toggle_focus()
    elseif act.kind == 'focustarget' then
        target_focus()
    elseif act.kind == 'journal' then
        G.jr_open(not G.jr.open)
    elseif act.kind == 'mounts' then
        G.mnt_open(not G.mnt.open)
    elseif act.kind == 'char' then
        G.char_open(not G.char.open)
    elseif act.kind == 'items' then
        G.inv_open(not G.inv.open)
    elseif act.kind == 'hideui' then
        hide_user = not hide_user
        apply_visible()
    elseif act.kind == 'untarget' then
        clear_target()
    elseif act.kind == 'page' then page(1, act.dir)
    elseif act.kind == 'cmd' then
        C.run(act.cmd)
    end
end

windower.register_event('keyboard', function(dik, pressed, flags, blocked)
    -- a key whose press Hydaelyn kept from the game: keep its release too, even if
    -- typing has ended since (otherwise FFXI sees a stray Enter/Escape release)
    if not pressed and held[dik] then
        held[dik] = nil
        if dik == C.DIK_LSHIFT or dik == C.DIK_RSHIFT then shift = false refresh() end
        if dik == C.DIK_LCTRL or dik == C.DIK_RCTRL then ctrl = false refresh() end
        if dik == C.DIK_LALT or dik == C.DIK_RALT then alt = false refresh() end
        return true
    end

    -- Shift/Ctrl/Alt: tracked for Hydaelyn; kept from the game while you type in a
    -- search box or pick a key in Options (Ctrl/Alt alone open FFXI's macro bar)
    local mod = (dik == C.DIK_LSHIFT or dik == C.DIK_RSHIFT) and 'shift' or
                (dik == C.DIK_LCTRL or dik == C.DIK_RCTRL) and 'ctrl' or
                (dik == C.DIK_LALT or dik == C.DIK_RALT) and 'alt' or nil
    if mod then
        if mod == 'shift' and shift ~= pressed then shift = pressed refresh() end
        if mod == 'ctrl' and ctrl ~= pressed then ctrl = pressed refresh() end
        if mod == 'alt' and alt ~= pressed then alt = pressed refresh() end
        if pressed and (typing or opt.capture) then
            held[dik] = true
            return true
        end
        return
    end

    -- typing in a search box: keys go to the box, not the game
    if typing then
        if not pressed then
            if held[dik] then held[dik] = nil return true end
            return
        end
        held[dik] = true
        local who = typing
        local cur = (who == 'editor') and (editor.filter or '') or (who == 'items' and (G.inv.filter or '')) or (opt.filter or '')
        if dik == 1 or dik == 28 or dik == 156 then      -- Escape / Enter: stop typing
            typing = nil
        elseif dik == 14 then                             -- Backspace
            cur = cur:sub(1, -2)
        elseif dik == 57 then
            cur = cur .. ' '
        else
            local name = C.DIK_NAME[dik]
            local ch = name and (#name == 1 and name or (name == 'minus' and '-') or nil)
            if ch then cur = cur .. ch end
        end
        if cur == '' then cur = nil end
        if who == 'editor' then editor.filter, editor.scroll = cur, 0
        elseif who == 'items' then G.inv.filter, G.inv.scroll, G.inv.sel = cur, 0, nil
        else opt.filter, opt.scroll = cur, 0 end
        if editor.open then draw_editor() end
        if opt.open then draw_options() end
        G.inv_draw()
        return true
    end

    -- Options window is waiting for a new key
    if opt.capture then
        if not pressed then
            if held[dik] then held[dik] = nil return true end
            return
        end
        held[dik] = true
        if dik == 1 then                      -- Escape: cancel
            opt.capture = nil
        elseif dik == 14 then                 -- Backspace: remove the key
            clear_key(opt.capture)
            opt.capture = nil
        elseif C.DIK_NAME[dik] then
            local combo = (ctrl and 'ctrl+' or '') .. (alt and 'alt+' or '') .. (shift and 'shift+' or '') .. C.DIK_NAME[dik]
            assign_key(opt.capture, combo)
            opt.capture = nil
        end
        draw_options()
        return true
    end
    -- Escape while locked on: release the lock, then clear (see clear_target)
    if dik == 1 and settings.esc_clear then
        if not pressed then
            if held[1] then held[1] = nil return true end
            return
        end
        if blocked or held[1] then return held[1] and true or nil end
        local info = windower.ffxi.get_info()
        if info.logged_in and not info.chat_open and not info.menu_open and not hide_cut then
            local p = windower.ffxi.get_player()
            if p and p.target_locked and windower.ffxi.get_mob_by_target('t') then
                -- locked on: Escape alone won't drop it, so release the lock first
                held[1] = true
                clear_target()
                return true
            end
        end
        return
    end

    local name = C.DIK_NAME[dik]
    if not name then return end
    if not pressed then
        if held[dik] then held[dik] = nil return true end
        return
    end
    if blocked then return end

    local info = windower.ffxi.get_info()
    if not info.logged_in or info.chat_open or hide_zone or hide_cut then return end

    local combo = (ctrl and 'ctrl+' or '') .. (alt and 'alt+' or '') .. (shift and 'shift+' or '') .. name
    local act = keymap[combo]
    if not act then return end
    if held[dik] then return true end   -- ignore key repeat
    held[dik] = true
    run_action(act)
    return true
end)

---------------------------------------------------------------- commands
C.HELP = {
    '//hy gearset save [name] | //hy gearset <name> - save or wear a gear set',
    '//hy layout save <name> | //hy layout <name> | //hy layout next - box layouts',
    '//hy todo daily|weekly <text> - add to your checklist (Timers window)',
    '//hy craft [text] - crafting log, or search recipes',
    '//hy fit - pull boxes that are off the screen back into view',
    '//hy teleport | //hy places | //hy pin [name] - warps, content spots, your pins',
    '//hy backup | //hy restore [name] - save or bring back all your setup',
    '//hy import <book> <set> - FFXI macros to bars 3 (Ctrl) and 4 (Alt)',
    '//hy warn hp <pct> | //hy warn buffs Refresh,Haste - warnings',
    '//hy edit  - open or close the editor (drag actions onto slots, drag slots to swap)',
    '//hy options  - keys, bars, targeting and extras in one window (or press O)',
    '//hy focus  - focus your target (F) | //hy hideui  - hide everything (Scroll Lock)',
    '//hy find <text>  - filter the editor list',
    '//hy set <bar> <slot> <action name>  - e.g. //hy set 2 1 cure iv',
    '//hy label <bar> <slot> <text> | //hy clear <bar> <slot>',
    '//hy page <row> <bar> | //hy page up|down  - which bar a row shows (bars 1-10)',
    '//hy show 1-5  - how many rows on screen | //hy lock | //hy unlock',
    '//hy cooldowns | dim | reminders | castbar  on|off',
    '//hy tab front|nearest | //hy frontangle <deg> | //hy range <yalms> | //hy untarget | //hy esc on|off | //hy tabunlock on|off',
    '//hy move  - show every box so you can drag it (again to finish)',
    '//hy items [name]  - item search: every bag, wardrobe and Mog House storage',
    '//hy char  - character window: gear, stats and job levels',
    '//hy mount [random|off|name]  - mount guide, random mount, dismount',
    '//hy journal  - story progress, quests in progress, tracked list',
    '//hy find  - close the Find box',
    '//hy timers | currency | emotes  - open those windows',
    '//hy alarm 20:00 <text> | in 10m <text> | vana 06:00 <text> | clear',
    '//hy countdown [10] [party]  - pull countdown on screen (party: also in party chat)',
    '//hy map  - show your own zone map with you on it (again to close)',
    '//hy track <text> | note <text> | done | clear  - your tracked list',
    '//hy mark 1-9 | clear | clearall | next  - kill-order marks on enemies',
    '//hy macrowait <sec>  - wait between actions in macros the editor builds',
    '//hy casttest  - show the cast bar so you can drag it | //hy castwidth <px>',
    '//hy target on|off  - target bar (drag its name to move) | //hy targetwidth <px>',
    '//hy icons | names | gameicons on|off | //hy iconsize <px> | //hy namesize <n> | //hy iconlist',
    '//hy reload (bars and keys.lua) | //hy new [char] | //hy which',
    '//hy pos <x> <y> [row] | //hy editpos <x> <y>',
}

local function toggle(key, arg)
    local a = arg and arg:lower()
    if a == 'on' then settings[key] = true elseif a == 'off' then settings[key] = false
    else settings[key] = not settings[key] end
    config.save(settings)
    msg(key .. ': ' .. (settings[key] and 'on' or 'off'))
end

windower.register_event('addon command', function(cmd, ...)
    local args = {...}
    cmd = cmd and cmd:lower() or 'help'
    if cmd == 'reload' then
        icon_cache, info_cache, icon_map = {}, {}, nil
        update_job_from_player()
        load_keys()
        C.add_new_keys()
        load_trusts()
        load_bars(true) refresh()
        if editor.open then build_list() draw_editor() end
        msg('Reloaded ' .. (active_file and short(active_file) or 'bars') .. ' and keys.lua')
    elseif cmd == 'edit' then
        open_editor(not editor.open)
    elseif cmd == 'options' or cmd == 'settings' or cmd == 'config' then
        options_toggle()
    elseif cmd == 'focus' then
        toggle_focus()
    elseif cmd == 'find' then
        G.rd_set(nil)
    elseif cmd == 'timers' or cmd == 'currency' or cmd == 'emotes' then
        local w = G.lw[cmd]
        G.lw_open(w, not w.open)
    elseif cmd == 'teleport' or cmd == 'tp' or cmd == 'places' then
        local w = G.lw[cmd == 'places' and 'places' or 'teleport']
        G.lw_open(w, not w.open)
    elseif cmd == 'pin' then
        G.pl_pin(args)
        G.lw.places.tab = 'My pins'
        if G.lw.places.open then G.lw_draw(G.lw.places) end
    elseif cmd == 'backup' then
        G.backup()
    elseif cmd == 'restore' then
        G.restore(table.concat(args, ' '))
    elseif cmd == 'import' then
        G.mc_import(args)
    elseif cmd == 'warn' then
        local sub = args[1] and args[1]:lower()
        if sub == 'hp' then settings.warn_hp = tonumber(args[2]) or 0
        elseif sub == 'buffs' then settings.warn_buffs = table.concat(args, ' ', 2)
        else msg('//hy warn hp <percent, 0 = off>  |  //hy warn buffs Refresh,Haste  (now: HP ' ..
                 tostring(settings.warn_hp) .. '%, buffs: ' .. tostring(settings.warn_buffs) .. ')') return end
        config.save(settings)
        msg('Warnings: HP below ' .. tostring(settings.warn_hp) .. '%, buffs: ' .. (settings.warn_buffs ~= '' and settings.warn_buffs or 'off'))
    elseif cmd == 'craft' or cmd == 'crafting' then
        local w = G.lw.craft
        if #args > 0 then
            w.filter, w.sel = table.concat(args, ' '), nil
            if w.open then w.scroll = 0 G.lw_draw(w) else G.lw_open(w, true) end
        else
            w.filter = nil
            G.lw_open(w, not w.open)
        end
    elseif cmd == 'alarm' then
        G.al_add(args)
    elseif cmd == 'todo' or cmd == 'checklist' then
        if #args > 0 then G.ck_add(args)
        else G.lw.timers.tab = 'Checklist' G.lw_open(G.lw.timers, not G.lw.timers.open) end
    elseif cmd == 'gearset' or cmd == 'gs' then
        G.gs_cmd(args)
    elseif cmd == 'layout' then
        G.ly_cmd(args)
    elseif cmd == 'fit' then
        if G.fit_screen(true) > 0 then windower.send_command('lua r hydaelyn') end
    elseif cmd == 'countdown' or cmd == 'cd' then
        local party = false
        for _, a in ipairs(args) do if a:lower() == 'party' or a:lower() == 'p' then party = true end end
        G.count_start(tonumber(args[1]) or 10, party)
    elseif cmd == 'expbar' then
        settings.exp_bar = not settings.exp_bar config.save(settings) G.xp_draw()
    elseif cmd == 'map' and args[1] and args[1]:lower() == 'flip' then
        settings.facing_flip = not settings.facing_flip
        config.save(settings)
        msg('Map arrow turning ' .. (settings.facing_flip and 'flipped' or 'normal'))
    elseif cmd == 'map' then
        -- your own zone's map with you on it, like FFXIV's minimap
        if G.rd.target and G.rd.target.me_only then G.rd_set(nil)
        else
            local inf = windower.ffxi.get_info()
            local z = inf and inf.zone
            G.rd.target = {me_only = true, zid = z, label = (z and res.zones[z] and res.zones[z].en) or 'My map'}
            if not G.rd_draw_map() then msg('No map picture for this zone.') G.rd.target = nil G.rd_hide() end
        end
    elseif cmd == 'journal' or cmd == 'quests' then
        G.jr_open(not G.jr.open)
    elseif cmd == 'track' then
        local sub = args[1] and args[1]:lower()
        if sub == 'note' then
            local i = G.jr.sel or #G.jr.tracked
            local e = G.jr.tracked[i]
            if not e then msg('Track something first.') return end
            e.note = table.concat(args, ' ', 2)
            msg('Note on ' .. e.name .. ': ' .. (e.note ~= '' and e.note or '(cleared)'))
        elseif sub == 'clear' then
            G.jr.tracked = {}
            msg('Tracked list cleared.')
        elseif sub == 'done' then
            local kept = {}
            for _, e in ipairs(G.jr.tracked) do if not G.jr_done_entry(e) then kept[#kept + 1] = e end end
            G.jr.tracked = kept
            msg('Removed finished quests.')
        elseif #args > 0 then
            G.jr.tracked[#G.jr.tracked + 1] = {name = table.concat(args, ' '), note = ''}
            G.jr.sel = #G.jr.tracked
            msg('Tracking: ' .. G.jr.tracked[#G.jr.tracked].name)
        else
            msg('//hy track <text> | note <text> | done | clear')
            return
        end
        G.jr_save() G.jr_trk_draw() G.jr_draw()
    elseif cmd == 'layers' then
        local n, vis, cov = 0, 0, 0
        for t in pairs(LAYER.all) do
            n = n + 1
            if LAYER.tvis(t) then vis = vis + 1 end
            if LAYER.cov[t] then cov = cov + 1 end
        end
        local open = {}
        for _, name in ipairs(LAYER.order) do if LAYER.wins[name].is_open() then open[#open + 1] = name end end
        msg(string.format('v%s. Text boxes %d, showing %d, hidden under windows %d. Open (back to front): %s',
            _addon.version, n, vis, cov, #open > 0 and table.concat(open, ', ') or 'none'))
        for _, name in ipairs(open) do
            local b = G.help.btn[name]
            if not b then msg('  ' .. name .. ': no ? button made')
            else
                local bx, by = b:pos()
                msg(string.format('  %s ?: showing %s, wanted %s, covered %s, at %s,%s',
                    name, tostring(LAYER.tvis(b)), tostring(LAYER.want[b]), tostring(LAYER.cov[b] or false),
                    tostring(bx), tostring(by)))
            end
        end
    elseif cmd == 'mount' or cmd == 'mounts' then
        local a = table.concat(args, ' ')
        if a == '' then G.mnt_open(not G.mnt.open)
        elseif a:lower() == 'random' then G.mnt_build() G.mnt_ride(nil)
        elseif a:lower() == 'off' then windower.send_command('input /dismount')
        else windower.send_command('input ' .. G.mnt_cmd(a)) end
    elseif cmd == 'char' or cmd == 'character' then
        G.char_open(not G.char.open)
    elseif cmd == 'bags' then
        -- what the game has told Windower about each bag
        local all = windower.ffxi.get_items() or {}
        local out = {}
        for _, bag in ipairs(C.BAGS) do
            local b = all[bag.key]
            if type(b) ~= 'table' then
                out[#out + 1] = bag.name .. ': none'
            else
                local n = 0
                for _, it in pairs(b) do if type(it) == 'table' and (it.id or 0) > 0 then n = n + 1 end end
                out[#out + 1] = bag.name .. ': ' .. n .. (b.max and ('/' .. b.max) or '') ..
                    (b.enabled == false and ' (off)' or '')
            end
        end
        for i = 1, #out, 4 do msg(table.concat(out, '   ', i, math.min(i + 3, #out))) end
    elseif cmd == 'items' or cmd == 'item' then
        G.inv.filter = #args > 0 and table.concat(args, ' ') or nil
        if not G.inv.open then G.inv_open(true)
        elseif #args == 0 then G.inv_open(false)       -- same button again closes it
        else G.inv_build() G.inv.scroll = 0 G.inv_draw() end
    elseif cmd == 'mark' then
        local a = args[1] and args[1]:lower()
        local t = windower.ffxi.get_mob_by_target('t')
        if a == 'clearall' then
            G.marks = {} msg('All marks cleared.')
        elseif a == 'next' then
            -- target the living marked mob with the lowest number
            local best, bn = nil, 99
            for id, n in pairs(G.marks) do
                local m = windower.ffxi.get_mob_by_id(id)
                if m and m.valid_target and (m.hpp or 0) > 0 and n < bn then best, bn = m, n end
            end
            if best then set_target(best) else msg('No marked enemies.') end
        elseif not t or t.spawn_type ~= 16 then
            msg('Target an enemy first.')
        elseif a == 'clear' then
            G.marks[t.id] = nil
        elseif tonumber(a) and tonumber(a) >= 1 and tonumber(a) <= 9 then
            for id, n in pairs(G.marks) do if n == tonumber(a) then G.marks[id] = nil end end
            G.marks[t.id] = tonumber(a)
        else
            msg('//hy mark 1-9 | clear | clearall | next')
        end
        update_target() update_enemies()
    elseif cmd == 'macrowait' and tonumber(args[1]) then
        settings.macro_wait = math.max(0.5, math.min(10, tonumber(args[1])))
        config.save(settings)
        msg('Macro wait: ' .. settings.macro_wait .. 's')
    elseif cmd == 'move' then
        G.set_move(not G.moving)
    elseif cmd == 'hideui' then
        hide_user = not hide_user
        apply_visible()
    elseif cmd == 'ofind' then
        opt.filter = #args > 0 and table.concat(args, ' ') or nil
        opt.scroll = 0
        if not opt.open then options_open(true) else draw_options() end
    elseif cmd == 'find' then
        editor.filter = #args > 0 and table.concat(args, ' ') or nil
        editor.scroll = 0
        if not editor.open then open_editor(true) else draw_editor() end
    elseif cmd == 'set' and tonumber(args[1]) and tonumber(args[2]) and args[3] then
        local b, s = tonumber(args[1]), tonumber(args[2])
        if b < 1 or b > C.MAX_BARS or s < 1 or s > C.SLOTS then msg('Bar is 1-' .. C.MAX_BARS .. ', slot is 1-10.') return end
        update_job_from_player()
        build_list()
        local name = table.concat(args, ' ', 3)
        local e = find_action(name)
        if e then assign(b, s, e) msg('Bar ' .. b .. ' slot ' .. s .. ': ' .. e.name)
        else msg('No action named "' .. name .. '" for this job.') end
    elseif cmd == 'label' and tonumber(args[1]) and tonumber(args[2]) and args[3] then
        local b, s = tonumber(args[1]), tonumber(args[2])
        local slot = bars[b] and bars[b][s]
        if slot and slot.cmd then
            slot.label = table.concat(args, ' ', 3):sub(1, 8)
            save_bars() refresh()
        else msg('That slot is empty.') end
    elseif cmd == 'clear' and tonumber(args[1]) and tonumber(args[2]) then
        assign(tonumber(args[1]), tonumber(args[2]), nil)
    elseif cmd == 'page' then
        local a = args[1] and args[1]:lower()
        if a == 'up' or a == 'down' then
            page(tonumber(args[2]) or 1, a == 'up' and 1 or -1)
        elseif tonumber(args[1]) and tonumber(args[2]) then
            local r, b = tonumber(args[1]), tonumber(args[2])
            if r < 1 or r > C.MAX_ROWS or b < 1 or b > C.MAX_BARS then msg('Row is 1-' .. C.MAX_ROWS .. ', bar is 1-' .. C.MAX_BARS .. '.') return end
            settings['row' .. r] = b
            config.save(settings) refresh()
        else
            local t = {}
            for r = 1, C.MAX_ROWS do t[#t + 1] = 'row ' .. r .. ' = bar ' .. row_base(r) end
            msg(table.concat(t, ', '))
        end
        if editor.open then draw_editor() end
    elseif cmd == 'new' then
        new_job_file(args[1] and args[1]:lower() == 'char')
        refresh()
    elseif cmd == 'which' then
        msg((job_tag() or 'no job') .. ' -> ' .. (active_file and short(active_file) or 'none'))
    elseif cmd == 'pos' and tonumber(args[1]) and tonumber(args[2]) then
        local r = tonumber(args[3]) or 1
        if r < 1 or r > C.MAX_ROWS then r = 1 end
        local p = bar_pos(r)
        p.x, p.y = tonumber(args[1]), tonumber(args[2])
        config.save(settings) refresh()
    elseif cmd == 'show' and tonumber(args[1]) then
        settings.shown = math.max(1, math.min(C.MAX_ROWS, tonumber(args[1])))
        config.save(settings) refresh() apply_visible()
        msg('Showing ' .. settings.shown .. ' row(s).')
    elseif cmd == 'icons' or cmd == 'names' or cmd == 'gameicons' then
        toggle(cmd == 'gameicons' and 'game_icons' or cmd, args[1])
        icon_cache = {}
        refresh() apply_visible()
    elseif cmd == 'targetwidth' and tonumber(args[1]) then
        settings.tgt_w = math.max(150, math.min(800, tonumber(args[1])))
        config.save(settings)
    elseif cmd == 'target' then
        toggle('target', args[1])
        if not settings.target then target_show(false) end
    elseif cmd == 'cooldowns' or cmd == 'dim' or cmd == 'reminders' or cmd == 'castbar' then
        toggle(cmd, args[1])
        refresh() apply_visible()
    elseif cmd == 'tab' and args[1] then
        local m = args[1]:lower()
        if m == 'front' or m == 'nearest' then
            settings.tab_mode = m config.save(settings)
            msg('Tab picks ' .. (m == 'front' and 'the nearest enemies in front of you.' or 'the nearest enemies anywhere.'))
        end
    elseif cmd == 'frontangle' and tonumber(args[1]) then
        settings.front_angle = math.max(10, math.min(180, tonumber(args[1]))) config.save(settings)
        msg('Tab view cone: ' .. settings.front_angle .. ' degrees each side.')
    elseif cmd == 'casttest' then
        cast.testing = not cast.testing
        if cast.testing then
            cast_start('Cast bar (drag this text to move it)', 30)
            msg('Cast bar shown for 30s. Drag its text to move it. //hy casttest again to hide.')
        else
            cast_end(true)
        end
    elseif cmd == 'castwidth' and tonumber(args[1]) then
        settings.cast_w = math.max(100, math.min(800, tonumber(args[1])))
        config.save(settings) cast_place()
    elseif cmd == 'namesize' and tonumber(args[1]) then
        settings.name_size = math.max(7, math.min(16, tonumber(args[1])))
        config.save(settings) refresh()
    elseif cmd == 'iconlist' then
        local seen, lines = {}, {
            'Icon file names for ' .. (job_tag() or '?') .. ' (' .. (active_file and short(active_file) or '') .. ')',
            'Put PNGs in icons/custom/ with these names. A file with the short name covers every tier.',
            '',
        }
        for b = 1, C.MAX_BARS do
            for i = 1, C.SLOTS do
                local sl = bars[b] and bars[b][i]
                local n = sl and sl.cmd and sl.cmd:match('"(.-)"')
                if n and not seen[n] then
                    seen[n] = true
                    local have = custom_icon(n)
                    local bn = base_name(n)
                    lines[#lines + 1] = string.format('%-22s %s', n .. '.png',
                        (bn ~= n and ('or ' .. bn .. '.png') or '') .. (have and '   (have it)' or ''))
                end
            end
        end
        local dir = C.ICON_DIR .. 'custom/'
        if not windower.dir_exists(dir) then windower.create_dir(dir) end
        local f = io.open(dir .. 'needed.txt', 'w')
        if f then f:write(table.concat(lines, '\n') .. '\n') f:close() end
        msg('Wrote icons/custom/needed.txt (' .. (#lines - 3) .. ' actions).')
    elseif cmd == 'iconsize' and tonumber(args[1]) then
        settings.icon_size = math.max(20, math.min(80, tonumber(args[1])))
        config.save(settings) refresh()
    elseif cmd == 'icon' and tonumber(args[1]) and tonumber(args[2]) then
        local b, sl = tonumber(args[1]), tonumber(args[2])
        local slot = bars[b] and bars[b][sl]
        if slot and slot.cmd then
            slot.icon = args[3] and table.concat(args, ' ', 3) or nil
            icon_cache = {}
            save_bars() refresh()
        else msg('That slot is empty.') end
    elseif cmd == 'lock' or cmd == 'unlock' then
        settings.locked = (cmd == 'lock')
        config.save(settings) apply_visible()
        msg(settings.locked and 'Bars locked.' or 'Bars unlocked. Drag the grips (bar number) to move them.')
    elseif cmd == 'editpos' and tonumber(args[1]) and tonumber(args[2]) then
        settings.editor.x, settings.editor.y = tonumber(args[1]), tonumber(args[2])
        config.save(settings) draw_editor()
    elseif cmd == 'range' and tonumber(args[1]) then
        settings.range = tonumber(args[1]) config.save(settings)
        msg('Tab range: ' .. settings.range)
    elseif cmd == 'use' and tonumber(args[1]) and tonumber(args[2]) then
        use_slot(tonumber(args[1]), tonumber(args[2]))
    elseif cmd == 'untarget' or cmd == 'cleartarget' then
        clear_target()
    elseif cmd == 'esc' then
        toggle('esc_clear', args[1])
    elseif cmd == 'tabunlock' then
        toggle('tab_unlock', args[1])
    elseif cmd == 'next' then cycle_target(1)
    elseif cmd == 'prev' then cycle_target(-1)
    else
        for _, l in ipairs(C.HELP) do msg(l) end
    end
end)

---------------------------------------------------------------- game events
-- your own casts drive the cast bar
windower.register_event('action', function(act)
    track_action(act)
    G.track(act)
    local me = windower.ffxi.get_player()
    if not me or act.actor_id ~= me.id then return end
    if act.category == 8 then
        if act.param == 24931 then          -- casting started
            local t = act.targets and act.targets[1]
            local a = t and t.actions and t.actions[1]
            local sp = a and res.spells[a.param]
            if sp then cast_start(sp.en, sp.cast_time) end
        elseif act.param == 28787 then      -- interrupted
            cast_end(false)
        end
    elseif act.category == 4 then           -- spell finished
        cast_end(true)
    end
end)

-- hide while zoning (0x00B = leaving the zone) and during cutscenes (status 4)
windower.register_event('incoming chunk', function(id, data)
    if id == 0x056 then pcall(G.jr_packet, data) end
    if id == 0x061 or id == 0x063 or id == 0x02D then pcall(G.xp_packet, id, data) end
    if id == 0x063 and data:byte(5) == 0x09 then pcall(G.ms_packet, data) end
    if id == 0x113 or id == 0x118 then pcall(G.cur_packet, id, data) end
    if id == 0x061 then
        G.char_stats(data)
        if G.char.open then G.char_draw() end
    end
    if id == 0x00B and not hide_zone then
        hide_zone = true
        cast.active = false
        debuffs, mbuffs, mob_cast = {}, {}, {}
        mob_target, aggro, resonance = {}, {}, {}
        focus_id = nil
        G.roll = nil
        G.marks = {}
        qstate.casting, qstate.cmd = false, nil
        apply_visible()
    end
end)

windower.register_event('zone change', function()
    hide_zone = true
    apply_visible()
    coroutine.schedule(function()
        hide_zone = false
        apply_visible()
        refresh()
    end, 3)
end)

windower.register_event('status change', function(new, old)
    local cut = (new == 4)
    if cut ~= hide_cut then
        hide_cut = cut
        apply_visible()
    end
end)

windower.register_event('job change', function(main_id, main_lv, sub_id, sub_lv)
    local m = res.jobs[main_id]
    local s = sub_id and sub_id > 0 and res.jobs[sub_id] or nil
    job.main = m and m.ens or job.main
    job.sub  = s and s.ens or nil
    load_bars()
    refresh()
    if editor.open then
        -- levels update a moment after the job change
        editor.selected = nil
        coroutine.schedule(function() build_list() draw_editor() end, 2)
    end
end)

---------------------------------------------------------------- out-of-combat fade
G.fade = {a = 1, applied = nil}

-- set how see-through one row is (f = 0..1)
local function fade_row(r, f)
    local row = rows[r]
    if not row then return end
    local a = math.floor(255 * f)
    for i = 1, C.SLOTS do
        row.icons[i]:alpha(a) row.frames[i]:alpha(a) row.glows[i]:alpha(a)
        local nm = row.names[i]
        nm:alpha(a) nm:stroke_alpha(a) nm:bg_alpha(math.floor(170 * f))
        local box = row.slots[i]
        box:alpha(a) box:stroke_alpha(math.floor(200 * f))
        if not settings.icons then box:bg_alpha(math.floor(180 * f)) end
        row.cds[i]:alpha(a) row.cds[i]:stroke_alpha(a)
        row.counts[i]:alpha(a) row.counts[i]:stroke_alpha(a)
    end
    row.grip:alpha(a) row.grip:bg_alpha(math.floor(180 * f))
end
C.after_draw = function(r) if G.fade.a < 0.999 then fade_row(r, G.fade.a) end end

local function mouse_on_bars()
    if not C.mx then return false end
    local sz = settings.icons and (settings.icon_size + 16) or 40
    for r = 1, shown_count() do
        local x1, y1 = slot_x(r, 1)
        local x2 = slot_x(r, C.SLOTS)
        if C.mx >= x1 - 30 and C.mx <= x2 + sz and C.my >= y1 - 6 and C.my <= y1 + sz then return true end
    end
    return false
end

function G.fade_step(dt)
    if not visible then return end
    local p = windower.ffxi.get_player()
    local active = not settings.combat_fade
        or (p and p.status == 1)                 -- weapon drawn
        or cast.active or qstate.casting          -- casting
        or editor.open or opt.open or G.moving
        or (C.fade_wake and wall.t < C.fade_wake)
        or mouse_on_bars()
    local goal = active and 1 or math.max(0.05, math.min(1, (tonumber(settings.fade_alpha) or 30) / 100))
    local a = G.fade.a
    if a < goal then a = math.min(goal, a + dt * 6)       -- fade in fast
    elseif a > goal then a = math.max(goal, a - dt * 1.5) end -- fade out slowly
    G.fade.a = a
    if G.fade.applied == nil or math.abs(G.fade.applied - a) > 0.01 or (a == goal and G.fade.applied ~= a) then
        G.fade.applied = a
        for r = 1, shown_count() do fade_row(r, a) end
    end
end

---------------------------------------------------------------- main loop
local loop_n = 0
local function loop()
    loop_n = loop_n + 1
    -- after Alt+Tab the key-up never arrives; clear modifiers when the game loses focus
    if windower.has_focus and not windower.has_focus() and (shift or ctrl or alt) then
        shift, ctrl, alt = false, false, false
        refresh()
    end
    cast_step(0.05)
    G.fly_step(0.05)
    if G.count then G.count_tick() end
    pcall(G.mb_tick)
    local ok, err = pcall(G.help_place)
    if not ok and not G.help.warned then G.help.warned = true msg('Help button problem: ' .. tostring(err)) end
    if G.bigbox and G.big_until and os.clock() > G.big_until then G.bigbox:hide() G.big_until = nil end
    if G.rd.target then G.rd_draw() end
    G.fade_step(0.05)
    cycle.clock = cycle.clock + 0.05
    wall.t = wall.t + 0.05
    if loop_n % 2 == 0 then
        local p = windower.ffxi.get_player()
        local cut = p and p.status == 4 or false
        if cut ~= hide_cut then hide_cut = cut apply_visible() end
        update_states()
        target_step(0.1)
        update_target()
        update_focus()
        if loop_n % 6 == 0 then update_enemies() end
        if loop_n % 10 == 0 then G.update_gauge() G.update_cd() end
        if loop_n % 4 == 0 then pcall(G.ms_draw) pcall(G.pb_draw) end
        if loop_n % 10 == 5 then pcall(G.wn_tick) end
        LAYER.occlude()
        if G.inv.open and loop_n % 60 == 0 then G.inv_build() G.inv_draw() end
        if G.char.open and loop_n % 20 == 0 then G.char_draw() end
        if loop_n % 20 == 0 then
            G.jr_trk_draw()
            pcall(G.al_tick)
            if G.lw.timers.open then G.lw_draw(G.lw.timers) end
            G.xp_draw()
        end
    end
    coroutine.schedule(loop, 0.05)
end

-- pull any box that is off the edge of this screen back into view
-- (settings made on a bigger screen, or defaults made for 1920x1080)
function G.fit_screen(say)
    local ws = windower.get_windower_settings and windower.get_windower_settings()
    if not ws then return 0 end
    local w, h = ws.ui_x_res or ws.x_res or 1920, ws.ui_y_res or ws.y_res or 1080
    local moved = 0
    for k, v in pairs(settings) do
        if type(v) == 'table' and tonumber(v.x) and tonumber(v.y) then
            local x, y = tonumber(v.x), tonumber(v.y)
            local nx = math.max(0, math.min(x, w - 120))
            local ny = math.max(0, math.min(y, h - 50))
            if nx ~= x or ny ~= y then v.x, v.y = nx, ny moved = moved + 1 end
        end
    end
    if moved > 0 then
        config.save(settings)
        msg(string.format('Moved %d box(es) onto your %dx%d screen. //hy move to place them.', moved, w, h))
    elseif say then
        msg('Everything is already on screen.')
    end
    return moved
end

windower.register_event('load', function()
    G.fit_screen()
    if not settings.moved_v14 then
        settings.bar1.x, settings.bar1.y = settings.pos.x, settings.pos.y
        settings.bar2.x, settings.bar2.y = settings.pos.x, settings.pos.y - 48
        settings.bar3.x, settings.bar3.y = settings.pos.x, settings.pos.y - 96
        settings.moved_v14 = true
        config.save(settings)
    end
    create_boxes()
    G.jr_trk_create()
    G.rd_create()
    G.xp_create()
    G.mb_create()
    G.ms_create()
    G.pb_create()
    G.jr_load()
    for _, name in ipairs(LAYER.order) do
        local w = LAYER.wins[name]
        LAYER.capture = {}
        w.create()
        G.help_make(name)
        LAYER.objs[name], LAYER.capture = LAYER.capture, nil
        for _, o in ipairs(LAYER.objs[name]) do LAYER.owner[o] = name end
        w.show(false)
    end
    LAYER.make_tip()
    create_castbar()
    create_target()
    create_enemies()
    create_focus()
    G.create()
    load_trusts()
    load_keys()
    C.add_new_keys()
    update_job_from_player()
    load_bars()
    refresh()
    apply_visible()
    if settings.hide_my_name then apply_nameless(false) end
    loop()
end)

windower.register_event('login', function()
    -- player data takes a moment to arrive after login
    coroutine.schedule(function()
        update_job_from_player()
        load_bars()
        refresh()
        apply_visible()
        G.jr.story, G.jr.cur, G.jr.done = {}, {}, {}
        G.jr_load()
        G.jr_trk_draw()
        if G.fit_screen() > 0 then windower.send_command('lua r hydaelyn') end
    end, 3)
end)

windower.register_event('logout', function()
    show(false)
    job.main, job.sub, job.name = nil, nil, nil
end)
