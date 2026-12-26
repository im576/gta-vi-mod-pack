--!strict
-- The locker screen: browse what was collected, try a piece on, wear it or change back.
-- Worn pieces stay listed in the locker, like clothes in the game's own wardrobe.
-- Game-independent; ch_wardrobe_view draws it.
local Categories = require("ch_categories")
local Garments = require("ch_garments")
local Locker = require("ch_locker")
local Names = require("ch_garment_names")

export type Entry = { id: string, piece: Garments.Piece, name: string, region: string, count: number }
export type Clothes = {
    worn: (ped: string, reply: (pieces: { Garments.Piece }?, why: string?) -> ()) -> (),
    change: (ped: string, off: { Garments.Piece }, on: { Garments.Piece }, reply: (ok: boolean, why: string?) -> ()) -> (),
    keep: (ped: string) -> (),
}
export type Wardrobe = {
    locker: Locker.Locker,
    clothes: Clothes,
    log: (string) -> (),
    ped: string?, -- whose wardrobe is open; nil while it is closed
    generation: number?,
    entries: { Entry },
    total: number,
    tab: number,
    cursor: number,
    before: { Garments.Piece }?, -- what they wore before trying things on
    trying: string?, -- the entry being tried on
    changing: number?, -- seconds left for a change that is still on its way
    undo: { Garments.Piece }?, -- closed during a change: what to put back on once it lands
    unfit: { [string]: boolean },
    note: string?,
    held: { [string]: number },
    was_down: { [string]: boolean },
}

local Wardrobe = {}

Wardrobe.TABS = {
    { label = "ALL", region = "" },
    { label = "TOPS", region = "upper" },
    { label = "BOTTOMS", region = "legs" },
    { label = "FOOTWEAR", region = "feet" },
    { label = "UNDERWEAR", region = "under" },
    { label = "ACCESSORIES", region = "extra" },
}
local LOAD_ROWS = 15 -- per tick
local REPEAT_FIRST, REPEAT_NEXT = 0.4, 0.12
local CHANGE_SECONDS = 8
local NO_FIT = "Doesn’t fit this character. It stays in the locker."

function Wardrobe.new(locker: Locker.Locker, clothes: Clothes, log: (string) -> ()): Wardrobe
    return {
        locker = locker, clothes = clothes, log = log, ped = nil, generation = nil,
        entries = {}, total = 0, tab = 1, cursor = 1, before = nil, trying = nil, changing = nil, undo = nil,
        unfit = {}, note = nil, held = {}, was_down = {},
    }
end

function Wardrobe.is_open(wardrobe: Wardrobe): boolean
    return wardrobe.ped ~= nil
end

function Wardrobe.region_name(region: string): string
    for _, tab in Wardrobe.TABS do
        if tab.region == region then
            return string.sub(tab.label, 1, 1) .. string.lower(string.sub(tab.label, 2))
        end
    end
    return ""
end

function Wardrobe.open(wardrobe: Wardrobe, ped: string)
    local generation, why = Locker.generation(wardrobe.locker)
    if generation == nil then
        wardrobe.log("the locker can't be opened: " .. tostring(why))
        return
    end
    wardrobe.ped, wardrobe.generation = ped, generation
    wardrobe.entries, wardrobe.total = {}, 1
    wardrobe.tab, wardrobe.cursor = 1, 1
    wardrobe.before, wardrobe.trying = nil, nil
    wardrobe.changing = if wardrobe.undo then CHANGE_SECONDS else nil
    wardrobe.unfit, wardrobe.note = {}, nil
    -- Buttons already down when it opens don't count.
    wardrobe.held, wardrobe.was_down = {}, setmetatable({}, { __index = function() return true end }) :: any
end

local function entry_of(row: Locker.Row): Entry
    local category = Categories[row.category]
    local name, color = Names.find(row.item)
    local label = if category then category.label else "ITEM"
    local text = name or (string.sub(label, 1, 1) .. string.lower(string.sub(label, 2)))
    return {
        id = row.item .. row.key,
        piece = { item = row.item, category = row.category, key = row.key },
        name = if color and color ~= "" then text .. ", " .. color else text,
        region = if category then category.region else "extra",
        count = row.count,
    }
end

local function load_more(wardrobe: Wardrobe)
    if #wardrobe.entries >= wardrobe.total then
        return
    end
    local rows, total = Locker.read(wardrobe.locker, LOAD_ROWS, #wardrobe.entries + 1)
    wardrobe.total = if rows then total else 0
    for _, row in rows or {} do
        table.insert(wardrobe.entries, entry_of(row))
    end
end

-- The entries under the current tab, newest first.
function Wardrobe.shown(wardrobe: Wardrobe): { Entry }
    local region = Wardrobe.TABS[wardrobe.tab].region
    if region == "" then
        return wardrobe.entries
    end
    local list: { Entry } = {}
    for _, entry in wardrobe.entries do
        if entry.region == region then
            table.insert(list, entry)
        end
    end
    return list
end

local function has(pieces: { Garments.Piece }, piece: Garments.Piece): boolean
    for _, other in pieces do
        if other.item == piece.item and other.category == piece.category then
            return true
        end
    end
    return false
end

-- Only clothes: the body, hair and anything unknown are never touched.
local function missing(from: { Garments.Piece }, other: { Garments.Piece }): { Garments.Piece }
    local list: { Garments.Piece } = {}
    for _, piece in from do
        if Categories[piece.category] and piece.item ~= "00000000" and not has(other, piece) then
            table.insert(list, piece)
        end
    end
    return list
end

-- Dresses the player in exactly `wanted`, whatever they have on now.
local function wear(wardrobe: Wardrobe, ped: string, wanted: { Garments.Piece }, reply: (ok: boolean, now: { Garments.Piece }) -> ())
    wardrobe.changing = CHANGE_SECONDS
    local generation = wardrobe.generation
    local function done(ok: boolean, now: { Garments.Piece })
        local undo = wardrobe.undo
        if undo then
            wardrobe.undo = nil
            if Locker.generation(wardrobe.locker) == generation then
                wear(wardrobe, ped, undo, function() end)
            end
        elseif wardrobe.ped == ped and wardrobe.changing then
            wardrobe.changing = nil
            reply(ok, now)
        end
    end
    wardrobe.clothes.worn(ped, function(now, why)
        if now == nil then
            wardrobe.log("can't read the player's clothes: " .. tostring(why))
            done(false, {})
            return
        end
        wardrobe.clothes.change(ped, missing(now, wanted), missing(wanted, now), function(ok, problem)
            if not ok then
                wardrobe.log("couldn't change clothes: " .. tostring(problem))
                done(false, now)
                return
            end
            wardrobe.clothes.worn(ped, function(after)
                done(after ~= nil, after or {})
            end)
        end)
    end)
end

local function change_back(wardrobe: Wardrobe, ped: string, note: string?)
    local before = wardrobe.before
    wardrobe.trying = nil
    if before == nil then
        wardrobe.note = note
        return
    end
    wear(wardrobe, ped, before, function(ok)
        wardrobe.before = nil
        wardrobe.note = if ok then note else "Couldn’t change back. Use the wardrobe’s outfits."
    end)
end

local function try_on(wardrobe: Wardrobe, ped: string, entry: Entry)
    local function dress(before: { Garments.Piece })
        wardrobe.before = before
        local wanted: { Garments.Piece } = {}
        for _, piece in before do
            if piece.category ~= entry.piece.category then
                table.insert(wanted, piece)
            end
        end
        table.insert(wanted, entry.piece) -- last, so it wins over anything it can't be worn with
        wear(wardrobe, ped, wanted, function(ok, now)
            if ok and has(now, entry.piece) then
                wardrobe.trying = entry.id
                wardrobe.note = nil
            else
                wardrobe.unfit[entry.id] = true
                change_back(wardrobe, ped, NO_FIT)
            end
        end)
    end
    if wardrobe.before then
        dress(wardrobe.before)
        return
    end
    wardrobe.clothes.worn(ped, function(pieces, why)
        if wardrobe.ped ~= ped then
            return
        elseif pieces then
            dress(pieces)
        else
            wardrobe.note = "Couldn’t change clothes."
            wardrobe.log("can't read the player's clothes: " .. tostring(why))
        end
    end)
end

local function accept(wardrobe: Wardrobe, ped: string)
    local entry = Wardrobe.shown(wardrobe)[wardrobe.cursor]
    if entry == nil then
        return
    elseif wardrobe.unfit[entry.id] then
        wardrobe.note = NO_FIT
    elseif wardrobe.trying == entry.id then
        wardrobe.clothes.keep(ped)
        wardrobe.before, wardrobe.trying = nil, nil
        wardrobe.note = "Wearing " .. entry.name
    else
        try_on(wardrobe, ped, entry)
    end
end

local function close(wardrobe: Wardrobe)
    wardrobe.ped, wardrobe.changing = nil, nil
    wardrobe.entries = {}
end

local function move(wardrobe: Wardrobe, by: number)
    local count = #Wardrobe.shown(wardrobe)
    if count > 0 then
        wardrobe.cursor = (wardrobe.cursor - 1 + by) % count + 1
        wardrobe.note = nil
    end
end

local function turn(wardrobe: Wardrobe, by: number)
    wardrobe.tab = (wardrobe.tab - 1 + by) % #Wardrobe.TABS + 1
    wardrobe.cursor = 1
    wardrobe.note = nil
end

-- A press, or a repeat while up or down stays held.
local function hit(wardrobe: Wardrobe, dt: number, down: { [string]: boolean }, name: string, repeats: boolean): boolean
    local was = wardrobe.was_down[name]
    if not down[name] then
        wardrobe.was_down[name] = false
        return false
    elseif not was then
        wardrobe.was_down[name] = true
        wardrobe.held[name] = REPEAT_FIRST
        return true
    elseif repeats and wardrobe.held[name] then
        wardrobe.held[name] -= dt
        if wardrobe.held[name] <= 0 then
            wardrobe.held[name] = REPEAT_NEXT
            return true
        end
    end
    return false
end

-- One tick while open. `ped` is the player now, or nil when they can't use the wardrobe.
-- `down` holds up, down, left, right, accept and back.
function Wardrobe.tick(wardrobe: Wardrobe, dt: number, ped: string?, down: { [string]: boolean })
    local owner = wardrobe.ped
    if owner == nil then
        return
    end
    if Locker.generation(wardrobe.locker) ~= wardrobe.generation then
        close(wardrobe) -- another story: whatever was tried on went with the old one
        return
    elseif ped ~= owner then
        if wardrobe.changing then
            wardrobe.undo = wardrobe.before
        elseif wardrobe.before then
            wear(wardrobe, owner, wardrobe.before, function() end)
        end
        close(wardrobe)
        return
    end
    load_more(wardrobe)
    if wardrobe.changing then
        wardrobe.changing -= dt
        if wardrobe.changing <= 0 then
            wardrobe.changing, wardrobe.undo = nil, nil
            wardrobe.note = "Couldn’t change clothes."
        end
    end
    local up = hit(wardrobe, dt, down, "up", true)
    local below = hit(wardrobe, dt, down, "down", true)
    local left = hit(wardrobe, dt, down, "left", false)
    local right = hit(wardrobe, dt, down, "right", false)
    local yes = hit(wardrobe, dt, down, "accept", false)
    local back = hit(wardrobe, dt, down, "back", false)
    if up then
        move(wardrobe, -1)
    elseif below then
        move(wardrobe, 1)
    elseif left then
        turn(wardrobe, -1)
    elseif right then
        turn(wardrobe, 1)
    elseif wardrobe.changing then
        return
    elseif yes then
        accept(wardrobe, owner)
    elseif back and wardrobe.before then
        change_back(wardrobe, owner, nil)
    elseif back then
        close(wardrobe)
    end
end

return Wardrobe
