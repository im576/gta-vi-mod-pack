--!strict
-- Finds the places around the player where a scene can start: furniture, vehicles, railings,
-- walls, ledges, showers, water and open ground. It looks at a little of the surroundings each
-- tick. `game` is cq_game, or a fake in the tests.
local Models = require("cq_models")
local Nudge = require("cq_nudge")
local People = require("cq_people")

export type Spot = {
    place: string, -- a place in cq_book
    name: string, -- for the log
    x: number, y: number, z: number, -- the floor there
    heading: number,
    top: number, -- how high the prompt floats
    away: number,
    left: number, -- seconds until it has to be found again
}
type Model = { key: string, kind: string, top: number, half: number }
export type Spots = {
    at: number,
    found: { [string]: Spot },
    homes: { [number]: boolean }, -- interiors with a bed or a shower in them
    side: number,
    wait: number,
}
export type Around = { interior: number, water: number, showers: { any } }

local Spots = {}

local PLACES: { [string]: string } = {
    B = "bed", L = "lounger", S = "sofa", N = "bench", H = "shower", T = "water", C = "counter", W = "towel",
}
local SEARCH, REACH = 6, 1.4 -- metres to look, metres from the edge to be offered
local PER_TICK = 12
local KEEP, KEEP_FURNITURE = 1.2, 3 -- seconds
local LOOK_EVERY = 0.12
local HIPS = 1
local NEAR, FAR = 0.35, 1.35 -- how far ahead a railing or a wall is looked for
local LOW, RAIL, WALL = 0.15, 0.75, 1.7 -- metres above the floor
local BEYOND = 0.1
local ANGLE = 20
local STAND_OFF = 0.3
local FLAT_REACH = 0.9
local CAR_LENGTH, CAR_WIDTH = 2.3, 0.95 -- half of an ordinary car's
local ONLY_WITHOUT_FURNITURE = 2.5
-- What to offer first when several are close.
local ORDER = {
    shower = 1, bed = 2, lounger = 2, sofa = 2, bench = 2, counter = 3, towel = 2, vehicle = 4, rail = 5, water = 6, wall = 7, ground = 8,
}

local MODELS: { Model } = {}
for i = 1, #Models, 26 do
    local row = string.sub(Models, i, i + 25)
    local wide, deep = tonumber(string.sub(row, 21, 23)) or 0, tonumber(string.sub(row, 24, 26)) or 0
    local kind = string.sub(row, 1, 1)
    if PLACES[kind] then
        table.insert(MODELS, {
            key = string.sub(row, 2, 17),
            kind = kind,
            top = (tonumber(string.sub(row, 18, 20)) or 0) / 100,
            half = math.max(wide, deep) / 200,
        })
    end
end
Spots.MODELS = MODELS

function Spots.new(): Spots
    return { at = 0, found = {}, homes = {}, side = 0, wait = 0 }
end

local function heading_to(dx: number, dy: number): number
    return math.deg(math.atan2(-dx, dy))
end

local function keep(spots: Spots, me: People.Person, key: string, spot: Spot)
    spot.away = math.sqrt((spot.x - me.x) ^ 2 + (spot.y - me.y) ^ 2)
    spots.found[key] = spot
end

local function drop(spots: Spots, key: string)
    spots.found[key] = nil
end

local function furniture(spots: Spots, game: any, me: People.Person, around: Around)
    for _ = 1, math.min(PER_TICK, #MODELS) do
        spots.at = spots.at % #MODELS + 1
        local model = MODELS[spots.at]
        local object = game.object(me.x, me.y, me.z, SEARCH, model.key)
        if object and math.abs(object.z - (me.z - HIPS)) < 1.3 then
            if around.interior ~= 0 and (model.kind == "B" or model.kind == "H") then
                spots.homes[around.interior] = true
            end
            local edge = math.sqrt((object.x - me.x) ^ 2 + (object.y - me.y) ^ 2) - model.half
            if edge <= REACH then
                keep(spots, me, model.key, {
                    place = PLACES[model.kind], name = model.key, x = object.x, y = object.y, z = me.z - HIPS,
                    heading = object.heading, top = math.clamp(model.top, 0.4, 1.3) + 0.15, away = 0, left = KEEP_FURNITURE,
                })
            else
                spots.found[model.key] = nil
            end
        end
    end
end

-- How far ahead something blocks the view of a point just above the floor, or nil.
local function blocked(see: (number, number, number) -> boolean, yaw: number): number?
    if see(yaw, FAR, LOW) then
        return nil
    end
    local near, far = NEAR, FAR
    for _ = 1, 4 do
        local middle = (near + far) / 2
        if see(yaw, middle, LOW) then
            near = middle
        else
            far = middle
        end
    end
    return far
end

-- A railing, a ledge or a wall in one direction: which, how far, and the way out from it.
function Spots.edge(see: (yaw: number, ahead: number, up: number) -> boolean, yaw: number): (string?, number, number)
    local reach = blocked(see, yaw)
    if reach == nil then
        return nil, 0, 0
    end
    local left, right = blocked(see, yaw + ANGLE), blocked(see, yaw - ANGLE)
    if left == nil or right == nil or math.abs(left - right) > 0.6 then
        return nil, 0, 0 -- a post, a person or a corner
    end
    local lx, ly = Nudge.from(0, 0, yaw + ANGLE, left, 0)
    local rx, ry = Nudge.from(0, 0, yaw - ANGLE, right, 0)
    local place = "bench"
    if not see(yaw, reach + BEYOND, WALL) then
        place = "wall"
    elseif not see(yaw, reach + BEYOND, RAIL) then
        place = "rail"
    end
    -- Out from the surface is a quarter turn from the line between the two points.
    local along = heading_to(rx - lx, ry - ly)
    return place, reach, (along - 90 + 180) % 360 - 180
end

local function edges(spots: Spots, game: any, me: People.Person, ped: string)
    local facing = heading_to(me.fx, me.fy)
    local yaw = facing + spots.side * 90
    local function see(turn: number, ahead: number, up: number): boolean
        local x, y = Nudge.from(me.x, me.y, turn, ahead, 0)
        return game.clear(ped, x, y, me.z - HIPS + up)
    end
    local key = "edge" .. spots.side
    local place, reach, out = Spots.edge(see, yaw)
    if place == nil then
        spots.found[key] = nil
        return
    end
    local x, y = Nudge.from(me.x, me.y, yaw, reach, 0)
    x, y = Nudge.from(x, y, out, STAND_OFF, 0)
    keep(spots, me, key, {
        place = place, name = place, x = x, y = y, z = me.z - HIPS, heading = out,
        top = if place == "bench" then 0.6 else 1.15, away = 0, left = KEEP,
    })
end

local function open_ground(spots: Spots, game: any, me: People.Person, ped: string)
    local facing = heading_to(me.fx, me.fy)
    local cx, cy = Nudge.from(me.x, me.y, facing, 0.8, 0)
    for i = 0, 4 do
        local turn, reach = i * 90, if i == 0 then 0 else FLAT_REACH
        local x, y = Nudge.from(cx, cy, facing + turn, reach, 0)
        if not game.clear(ped, x, y, me.z - HIPS + LOW) or game.clear(ped, x, y, me.z - HIPS - 0.25) then
            drop(spots, "ground")
            return
        end
    end
    keep(spots, me, "ground", {
        place = "ground", name = "ground", x = cx, y = cy, z = me.z - HIPS, heading = facing + 180,
        top = 0.9, away = 0, left = KEEP,
    })
end

-- The side of a parked vehicle the player stands at.
function Spots.beside(car: { x: number, y: number, heading: number }, x: number, y: number): (number, number, number)
    local h = math.rad(car.heading)
    local dx, dy = x - car.x, y - car.y
    local ahead = -math.sin(h) * dx + math.cos(h) * dy
    local side = math.cos(h) * dx + math.sin(h) * dy
    if math.abs(ahead) > CAR_LENGTH - 0.3 and math.abs(side) < CAR_WIDTH + 0.4 then
        local way = math.sign(ahead)
        local sx, sy = Nudge.from(car.x, car.y, car.heading, way * (CAR_LENGTH + STAND_OFF), 0)
        return sx, sy, car.heading + (if way > 0 then 0 else 180)
    end
    local way = if side >= 0 then 1 else -1
    local along = math.clamp(ahead, -CAR_LENGTH * 0.6, CAR_LENGTH * 0.6)
    local sx, sy = Nudge.from(car.x, car.y, car.heading, along, way * (CAR_WIDTH + STAND_OFF))
    return sx, sy, car.heading - way * 90
end

local function vehicle(spots: Spots, game: any, me: People.Person)
    drop(spots, "vehicle")
    local car = game.vehicle(me.x, me.y, me.z, 4)
    if car == nil or car.boat or car.taken or car.speed > 0.3 then
        return
    end
    local x, y, heading = Spots.beside(car, me.x, me.y)
    if (x - me.x) ^ 2 + (y - me.y) ^ 2 <= 1.1 ^ 2 then
        keep(spots, me, "vehicle", {
            place = "vehicle", name = "vehicle", x = x, y = y, z = me.z - HIPS, heading = heading, top = 1.1, away = 0, left = KEEP,
        })
    end
end

local function water(spots: Spots, me: People.Person, around: Around)
    drop(spots, "pool")
    if around.water > 0.25 and around.water < 0.75 and me.speed < 0.6 then
        local facing = heading_to(me.fx, me.fy)
        local x, y = Nudge.from(me.x, me.y, facing, 0.6, 0)
        keep(spots, me, "pool", {
            place = "water", name = "water", x = x, y = y, z = me.z - HIPS, heading = facing + 180, top = 1.3, away = 0, left = KEEP,
        })
    end
end

local function showers(spots: Spots, me: People.Person, around: Around)
    for i, shower in around.showers do
        local away = math.sqrt((shower.x - me.x) ^ 2 + (shower.y - me.y) ^ 2)
        if away < SEARCH and math.abs(shower.z - me.z) < 1.5 then
            if around.interior ~= 0 then
                spots.homes[around.interior] = true
            end
            if away < 1.8 then
                keep(spots, me, "shower" .. i, {
                    place = "shower", name = "learned shower", x = shower.x, y = shower.y, z = shower.z - HIPS,
                    heading = shower.heading, top = 1.3, away = 0, left = KEEP,
                })
            end
        end
    end
end

function Spots.tick(spots: Spots, game: any, dt: number, ped: string, me: People.Person, around: Around)
    for key, spot in spots.found do
        spot.left -= dt
        spot.away = math.sqrt((spot.x - me.x) ^ 2 + (spot.y - me.y) ^ 2)
        if spot.left <= 0 then
            spots.found[key] = nil
        end
    end
    furniture(spots, game, me, around)
    spots.wait -= dt
    if spots.wait > 0 then
        return
    end
    spots.wait = LOOK_EVERY
    spots.side = (spots.side + 1) % 6
    if spots.side < 4 then
        edges(spots, game, me, ped)
    elseif spots.side == 4 then
        open_ground(spots, game, me, ped)
    else
        vehicle(spots, game, me)
        water(spots, me, around)
        showers(spots, me, around)
    end
end

function Spots.clear(spots: Spots)
    table.clear(spots.found)
end

-- The best place now. `home` is for the partner without holding hands: only furniture, and only
-- where people live.
function Spots.best(spots: Spots, home: boolean, interior: number): Spot?
    local furnished = false
    for key, spot in spots.found do
        if #key == 16 and spot.away < ONLY_WITHOUT_FURNITURE then
            furnished = true
        end
    end
    local best: Spot? = nil
    for key, spot in spots.found do
        local offered = if home then spots.homes[interior] == true and (#key == 16 or spot.place == "shower")
            else not (furnished and spot.place == "ground")
        if offered and (best == nil or ORDER[spot.place] < ORDER[best.place]
            or (ORDER[spot.place] == ORDER[best.place] and spot.away < best.away)) then
            best = spot
        end
    end
    return best
end

return Spots
