--!strict
-- What the mod remembers between sessions: favourites, corrections from Line Up and the showers
-- it has learned. Kept small. `store` is vise.storage, or a table in the tests.
local Nudge = require("cq_nudge")

export type Shower = { x: number, y: number, z: number, heading: number }
export type Store = { get: (string) -> any, set: (string, any) -> any }
export type Saves = {
    store: Store,
    favourites: { [string]: boolean },
    nudges: { [string]: Nudge.Nudge },
    order: { string }, -- keys of `nudges`, oldest first
    showers: { Shower },
}

local Saves = {}

local FAVOURITES, NUDGES, SHOWERS = "favourites", "line_ups", "showers"
local MOST_FAVOURITES, MOST_NUDGES, MOST_SHOWERS = 40, 60, 12
local SAME_SHOWER = 2 -- metres

local function text(store: Store, name: string): string
    local ok, value = pcall(store.get, name)
    return if ok and type(value) == "string" then value else ""
end

function Saves.load(store: Store): Saves
    local saves: Saves = { store = store, favourites = {}, nudges = {}, order = {}, showers = {} }
    for id in string.gmatch(text(store, FAVOURITES), "[^;]+") do
        saves.favourites[id] = true
    end
    for key, packed in string.gmatch(text(store, NUDGES), "([^=;]+)=([^;]+)") do
        local nudge = Nudge.unpack(packed :: string)
        if nudge and saves.nudges[key] == nil then
            saves.nudges[key] = nudge
            table.insert(saves.order, key)
        end
    end
    for entry in string.gmatch(text(store, SHOWERS), "[^;]+") do
        local n: { number } = {}
        for part in string.gmatch(entry, "[^,]+") do
            table.insert(n, tonumber(part) or 0 / 0)
        end
        if #n == 4 and n[1] == n[1] and n[2] == n[2] and n[3] == n[3] and n[4] == n[4] then
            table.insert(saves.showers, { x = n[1], y = n[2], z = n[3], heading = n[4] })
        end
    end
    return saves
end

local function put(saves: Saves, name: string, value: string)
    pcall(saves.store.set, name, value)
end

-- Adds or removes a favourite. Answers whether it is one now.
function Saves.toggle_favourite(saves: Saves, id: string): boolean
    local count, ids = 0, {}
    if saves.favourites[id] then
        saves.favourites[id] = nil
    else
        saves.favourites[id] = true
    end
    for favourite in saves.favourites do
        table.insert(ids, favourite)
        count += 1
    end
    if count > MOST_FAVOURITES then
        saves.favourites[id] = nil
        return false
    end
    table.sort(ids)
    put(saves, FAVOURITES, table.concat(ids, ";"))
    return saves.favourites[id] == true
end

function Saves.nudge(saves: Saves, key: string): Nudge.Nudge
    local kept = saves.nudges[key]
    return if kept then Nudge.copy(kept) else Nudge.new()
end

function Saves.keep_nudge(saves: Saves, key: string, nudge: Nudge.Nudge)
    local at = table.find(saves.order, key)
    if at then
        table.remove(saves.order, at)
    end
    saves.nudges[key] = nil
    if not Nudge.is_none(nudge) then
        saves.nudges[key] = Nudge.copy(nudge)
        table.insert(saves.order, key)
    end
    while #saves.order > MOST_NUDGES do
        saves.nudges[table.remove(saves.order, 1) :: string] = nil
    end
    local rows = {}
    for _, name in saves.order do
        table.insert(rows, name .. "=" .. Nudge.pack(saves.nudges[name]))
    end
    put(saves, NUDGES, table.concat(rows, ";"))
end

-- Remembers where the player used a shower. Answers whether it is new.
function Saves.learn_shower(saves: Saves, shower: Shower): boolean
    for _, known in saves.showers do
        if (known.x - shower.x) ^ 2 + (known.y - shower.y) ^ 2 + (known.z - shower.z) ^ 2 < SAME_SHOWER ^ 2 then
            return false
        end
    end
    table.insert(saves.showers, shower)
    if #saves.showers > MOST_SHOWERS then
        table.remove(saves.showers, 1)
    end
    local rows = {}
    for _, known in saves.showers do
        table.insert(rows, string.format("%.2f,%.2f,%.2f,%.0f", known.x, known.y, known.z, known.heading))
    end
    put(saves, SHOWERS, table.concat(rows, ";"))
    return true
end

return Saves
