--!strict
-- The clothing locker, kept with the current story save. Every change reads the saved locker,
-- edits it and writes it back, so a different story or a failed write never mixes in.
-- The backend is vise.gameui's save_get / save_set, passed in so tests can fail it on purpose.
--
-- A script gets 4,096 bytes in a story save, so a row holds only the item, its look (color and
-- style) and its category, packed into 22 characters, then the count when it isn't 1.
-- Names and colors are looked up from the item.
local Names = require("ch_garment_names")

export type Item = { item: string, key: string, category: string }
export type Row = { count: number, item: string, key: string, category: string }
export type Backend = {
    get: (name: string) -> (number | boolean, string?, string?),
    set: (name: string, generation: number, payload: string) -> (boolean, string?),
}
export type Receipt = { generation: number, packed: { string } }
export type Locker = { backend: Backend }

local Locker = {}

Locker.BLOB = "clothing-handcuffs.locker"
Locker.MAX_BYTES = 4096
local HEADER = "CHL1"
local NO_KEY = "0000000000000000"
local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local PACKED = 22

-- 32 hex digits to 22 characters and back.
local function pack(hex: string): string
    local out, bits, held = {}, 0, 0
    for i = 1, #hex do
        bits = bits * 16 + (tonumber(string.sub(hex, i, i), 16) :: number)
        held += 4
        if held >= 6 then
            held -= 6
            local digit = bits // 2 ^ held
            bits -= digit * 2 ^ held
            table.insert(out, string.sub(DIGITS, digit + 1, digit + 1))
        end
    end
    if held > 0 then
        local digit = bits * 2 ^ (6 - held)
        table.insert(out, string.sub(DIGITS, digit + 1, digit + 1))
    end
    return table.concat(out)
end

local function unpack_hex(text: string): string
    local out, bits, held = {}, 0, 0
    for i = 1, #text do
        bits = bits * 64 + (string.find(DIGITS, string.sub(text, i, i), 1, true) :: number) - 1
        held += 6
        while held >= 4 and #out < 32 do
            held -= 4
            local digit = bits // 2 ^ held
            bits -= digit * 2 ^ held
            table.insert(out, string.format("%X", digit))
        end
    end
    return table.concat(out)
end

-- The look key starts with the item, low byte first.
local function key_head(item: string): string
    return string.sub(item, 7, 8) .. string.sub(item, 5, 6) .. string.sub(item, 3, 4) .. string.sub(item, 1, 2)
end

-- A garment's 22 characters.
local function mark(item: Item): string
    local look = if item.key == "-" then NO_KEY else string.sub(item.key, 9, 24)
    return pack(item.item .. look .. item.category)
end

-- The saved lines, or nil when the text is not a locker this version understands. It is then
-- left alone. Changes work on these lines: unpacking a full locker takes too long for one tick.
local function split(text: string): { string }?
    if text == "" then
        return { HEADER }
    end
    local lines = string.split(text, "\n")
    if lines[1] ~= HEADER then
        return nil
    end
    for i = 2, #lines do
        local count = string.sub(lines[i], PACKED + 1)
        if string.find(lines[i], "^[%w+/]+$") == nil or #lines[i] < PACKED
            or (count ~= "" and string.find(count, "^[1-9]%d*$") == nil) then
            return nil
        end
    end
    return lines
end

local function row_of(line: string): Row
    local hex = unpack_hex(string.sub(line, 1, PACKED))
    local item, look = string.sub(hex, 1, 8), string.sub(hex, 9, 24)
    return {
        count = tonumber(string.sub(line, PACKED + 1)) or 1,
        item = item,
        key = if look == NO_KEY then "-" else key_head(item) .. look,
        category = string.sub(hex, 25, 32),
    }
end

local function with_count(packed: string, count: number): string
    return if count == 1 then packed else string.format("%s%d", packed, count)
end

function Locker.new(backend: Backend): Locker
    return { backend = backend }
end

-- The saved lines and the story load they belong to; or nil and why.
local function load(locker: Locker): ({ string }?, number, string?)
    local ok, generation, payload, why = pcall(locker.backend.get, Locker.BLOB)
    if not ok then
        return nil, 0, tostring(generation)
    elseif type(generation) ~= "number" then
        return nil, 0, tostring(why or payload)
    end
    local lines = split(payload or "")
    return lines, generation, if lines then nil else "the saved locker is unreadable"
end

local function save(locker: Locker, generation: number, lines: { string }): (boolean, string?)
    local payload = table.concat(lines, "\n")
    if #payload > Locker.MAX_BYTES then
        return false, "the locker is full"
    end
    local ok, saved, why = pcall(locker.backend.set, Locker.BLOB, generation, payload)
    if not ok then
        return false, tostring(saved)
    end
    return saved == true, why
end

local function find(lines: { string }, packed: string): (number?, number)
    for i = 2, #lines do
        if string.sub(lines[i], 1, PACKED) == packed then
            return i, tonumber(string.sub(lines[i], PACKED + 1)) or 1
        end
    end
    return nil, 0
end

-- The story load the locker belongs to, or nil and why it can't be read.
function Locker.generation(locker: Locker): (number?, string?)
    local lines, generation, why = load(locker)
    return if lines then generation else nil, why
end

-- Up to `limit` rows (all without one) from row `first`, newest first, and how many rows there
-- are; or nil and why. A full locker is too much to unpack in one tick.
function Locker.read(locker: Locker, limit: number?, first: number?): ({ Row }?, number, string?)
    local lines, _, why = load(locker)
    if lines == nil then
        return nil, 0, why
    end
    local rows: { Row } = {}
    local from = (first or 1) + 1
    for i = from, math.min(#lines, from + (limit or #lines) - 1) do
        table.insert(rows, row_of(lines[i]))
    end
    return rows, #lines - 1, nil
end

-- Adds garments in one write, all or none, the first one newest. The receipt undoes them, or
-- some of them, if they turn out to be still on the person.
function Locker.add(locker: Locker, items: { Item }): (Receipt?, string?)
    local lines, generation, why = load(locker)
    if lines == nil then
        return nil, why
    end
    local packed: { string } = {}
    for i = #items, 1, -1 do
        packed[i] = mark(items[i])
        local at, count = find(lines, packed[i])
        if at then
            table.remove(lines, at)
        end
        table.insert(lines, 2, with_count(packed[i], count + 1))
    end
    local saved, problem = save(locker, generation, lines)
    if not saved then
        return nil, problem or "the save was refused"
    end
    return { generation = generation, packed = packed }, nil
end

-- Takes back an add. True once the locker no longer counts it.
function Locker.undo(locker: Locker, receipt: Receipt): boolean
    local lines, generation = load(locker)
    if lines == nil then
        return false
    elseif generation ~= receipt.generation or #receipt.packed == 0 then
        return true -- another story was loaded: the add went with the old one
    end
    for _, packed in receipt.packed do
        local at, count = find(lines, packed)
        if at and count > 1 then
            lines[at] = with_count(packed, count - 1)
        elseif at then
            table.remove(lines, at)
        end
    end
    return (save(locker, generation, lines))
end

-- "Work Jacket (Black) x2, Boots and 12 more", for the log.
function Locker.describe(locker: Locker): string
    local rows, total, why = Locker.read(locker, 5)
    if rows == nil then
        return "unavailable, " .. tostring(why)
    elseif total == 0 then
        return "empty"
    end
    local parts = {}
    for _, row in rows do
        local name, color = Names.find(row.item)
        local text = (name or ("item " .. row.item)) .. (if color then " (" .. color .. ")" else "")
        table.insert(parts, if row.count > 1 then string.format("%s x%d", text, row.count) else text)
    end
    return table.concat(parts, ", ") .. (if total > #rows then string.format(" and %d more", total - #rows) else "")
end

return Locker
