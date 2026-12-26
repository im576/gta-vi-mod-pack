--!strict
-- Handcuffs on the ground. A police officer who dies may drop a pair, decided once per officer,
-- and someone who is freed leaves the player's pair behind.
-- The mod remembers the spot and shows a label there; walking over it picks the pair up.
-- Game-independent.
local People = require("ch_people")

export type Spot = {
    x: number, y: number, z: number,
    left: number,
    told: boolean?, -- the player heard that they can't carry it, until they step away
    ped: string?, -- the officer: the spot stays with the body while it still moves
}
export type Drops = {
    chance: () -> number, -- percent
    random: () -> number,
    seen: { [string]: boolean },
    order: { string },
    spots: { Spot },
}

local Drops = {}

local REMEMBERED = 256
local MAX_SPOTS = 8
local SPOT_SECONDS = 600
local PICKUP_REACH = 1.2
local PICKUP_HEIGHT = 2 -- a body's middle is lower than a standing player's
local LABEL_REACH = 10

function Drops.new(chance: () -> number, random: (() -> number)?): Drops
    return { chance = chance, random = random or math.random :: any, seen = {}, order = {}, spots = {} }
end

function Drops.reset(drops: Drops)
    drops.seen, drops.order, drops.spots = {}, {}, {}
end

function Drops.leave(drops: Drops, person: People.Person, ped: string?)
    table.insert(drops.spots, { x = person.x, y = person.y, z = person.z, left = SPOT_SECONDS, ped = ped })
    if #drops.spots > MAX_SPOTS then
        table.remove(drops.spots, 1)
    end
end

-- Looks at one person. True when they just dropped a pair.
function Drops.see(drops: Drops, id: string, ped: string, person: People.Person): boolean
    if not People.killed(person) or drops.seen[id] or not People.officer(person) then
        return false
    end
    drops.seen[id] = true
    table.insert(drops.order, id)
    if #drops.order > REMEMBERED then
        drops.seen[table.remove(drops.order, 1) :: string] = nil
    end
    if drops.random() * 100 >= drops.chance() then
        return false
    end
    Drops.leave(drops, person, ped)
    return true
end

-- Moves each officer's spot along with the body.
function Drops.follow(drops: Drops, find: (ped: string) -> People.Person?)
    for _, spot in drops.spots do
        local person = if spot.ped then find(spot.ped) else nil
        if person then
            spot.x, spot.y, spot.z = person.x, person.y, person.z
        else
            spot.ped = nil
        end
    end
end

local function away(spot: Spot, me: People.Person): number
    return math.sqrt((me.x - spot.x) ^ 2 + (me.y - spot.y) ^ 2)
end

-- "taken" when the player just walked over a pair, "full" once when they can't carry another.
function Drops.tick(drops: Drops, dt: number, me: People.Person, room: boolean): ("taken" | "full")?
    for i = #drops.spots, 1, -1 do
        local spot = drops.spots[i]
        spot.left -= dt
        local near = away(spot, me) <= PICKUP_REACH and math.abs(me.z - spot.z) <= PICKUP_HEIGHT
        if spot.left <= 0 then
            table.remove(drops.spots, i)
        elseif near and room then
            table.remove(drops.spots, i)
            return "taken"
        elseif near and not spot.told then
            spot.told = true
            return "full"
        elseif not near then
            spot.told = false
        end
    end
    return nil
end

-- The closest pair near enough to label.
function Drops.closest(drops: Drops, me: People.Person): Spot?
    local best: Spot?, best_away = nil, LABEL_REACH
    for _, spot in drops.spots do
        local distance = away(spot, me)
        if distance < best_away then
            best, best_away = spot, distance
        end
    end
    return best
end

return Drops
