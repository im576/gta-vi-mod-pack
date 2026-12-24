--!strict
-- mk_sim: a small simulated world for VISE offline tests (tests/*.test.luau only).
--
-- It keeps peds and vehicles with positions, headings, and speeds, moves them each step with a
-- simple acceleration model, and answers the mod's entity natives through vise_test fakes.
--
--   local T = require("vise_test")
--   local Sim = require("mk_sim")
--
--   T.test("warns on the highway", function()
--       local world = Sim.new()
--       local me = world:ped({ player = true })
--       local car = world:vehicle({ x = 0, y = 0, heading = 90 })
--       world:enter(me, car)
--       world:drive(car, { target_mps = 31, accel = 4 })
--       world:run(10000)
--       T.logged("threshold reached")
--   end)
--
-- Limits: vise_test fakes answer the same value whatever the arguments, so entity queries
-- (coords, speed, heading, exists) answer for one entity at a time: the "focus". By default the
-- focus is the player's vehicle, or the player on foot. Use world:focus(id) when the mod tracks
-- a particular NPC. Seat queries answer for the driver's seat of the player's vehicle. This is
-- a model for testing mod decisions, not the game's physics or AI.

local T = require("vise_test")

export type Behavior = "idle" | "walk_to" | "follow" | "flee"

export type Entity = {
    id: number,
    kind: "ped" | "vehicle",
    x: number,
    y: number,
    z: number,
    heading: number, -- degrees, GTA convention: 0 faces +y, 90 faces -x
    speed: number, -- m/s
    target_mps: number,
    accel: number,
    brake: number,
    exists: boolean,
    health: number,
    vehicle: number?, -- peds: the vehicle they are in
    seat: number?,
    behavior: Behavior,
    goal: { x: number, y: number }?,
    other: number?, -- follow / flee target
    pace: number, -- on-foot speed the current behavior moves at
}

export type World = {
    entities: { [number]: Entity },
    player: number?,
    focused: number?,
    time: number,
    -- methods
    ped: (self: World, opts: { [string]: any }?) -> number,
    vehicle: (self: World, opts: { [string]: any }?) -> number,
    enter: (self: World, ped: number, vehicle: number, seat: number?) -> (),
    leave: (self: World, ped: number) -> (),
    drive: (self: World, vehicle: number, opts: { target_mps: number, accel: number?, brake: number? }) -> (),
    set_speed: (self: World, id: number, mps: number) -> (),
    walk_to: (self: World, ped: number, x: number, y: number, mps: number?) -> (),
    follow: (self: World, ped: number, other: number, mps: number?) -> (),
    flee: (self: World, ped: number, other: number, mps: number?) -> (),
    remove: (self: World, id: number) -> (),
    focus: (self: World, id: number?) -> (),
    get: (self: World, id: number) -> Entity,
    distance: (self: World, a: number, b: number) -> number,
    driver_of: (self: World, vehicle: number) -> number?,
    step: (self: World, seconds: number) -> (),
    sync: (self: World) -> (),
    run: (self: World, ms: number, step_ms: number?) -> (),
}

local Sim = {}
local World = {}
World.__index = World

-- Entity ids keep counting across worlds, so a new world never reuses a handle the mod may
-- still remember from the previous test.
local next_id = 100

local function approach(current: number, target: number, up: number, down: number, dt: number): number
    if current < target then
        return math.min(target, current + up * dt)
    end
    return math.max(target, current - down * dt)
end

local function heading_towards(e: Entity, x: number, y: number): number
    -- GTA headings: 0 faces +y and angles grow counter-clockwise.
    return (math.deg(math.atan2(-(x - e.x), y - e.y)) + 360) % 360
end

function Sim.new(): World
    local world = setmetatable({
        entities = {},
        player = nil,
        focused = nil,
        time = 0,
    }, World)
    T.reset()
    return (world :: any) :: World
end

local function spawn(world: World, kind: "ped" | "vehicle", opts: { [string]: any }?): number
    local o = opts or {}
    local id = next_id
    next_id += 1
    world.entities[id] = {
        id = id,
        kind = kind,
        x = o.x or 0,
        y = o.y or 0,
        z = o.z or 0,
        heading = o.heading or 0,
        speed = o.speed or 0,
        target_mps = o.speed or 0,
        accel = o.accel or (if kind == "vehicle" then 3 else 2),
        brake = o.brake or (if kind == "vehicle" then 8 else 4),
        exists = true,
        health = o.health or 200,
        vehicle = nil,
        seat = nil,
        behavior = "idle",
        goal = nil,
        other = nil,
        pace = 0,
    }
    return id
end

function World.ped(self: World, opts: { [string]: any }?): number
    local id = spawn(self, "ped", opts)
    if opts and opts.player then
        self.player = id
    end
    self:sync()
    return id
end

function World.vehicle(self: World, opts: { [string]: any }?): number
    local id = spawn(self, "vehicle", opts)
    self:sync()
    return id
end

function World.get(self: World, id: number): Entity
    local e = self.entities[id]
    assert(e, "mk_sim: unknown entity " .. tostring(id))
    return e
end

function World.driver_of(self: World, vehicle: number): number?
    for id, e in self.entities do
        if e.kind == "ped" and e.exists and e.vehicle == vehicle and e.seat == -1 then
            return id
        end
    end
    return nil
end

function World.enter(self: World, ped: number, vehicle: number, seat: number?)
    local p, v = self:get(ped), self:get(vehicle)
    local s = seat or -1
    if s == -1 then
        local current = self:driver_of(vehicle)
        assert(current == nil or current == ped, "mk_sim: the driver's seat is taken")
    end
    p.vehicle, p.seat = vehicle, s
    p.x, p.y, p.z, p.heading, p.speed, p.target_mps = v.x, v.y, v.z, v.heading, v.speed, v.speed
    p.behavior = "idle"
    self:sync()
end

function World.leave(self: World, ped: number)
    local p = self:get(ped)
    p.vehicle, p.seat = nil, nil
    p.speed, p.target_mps = 0, 0
    self:sync()
end

function World.drive(self: World, vehicle: number, opts: { target_mps: number, accel: number?, brake: number? })
    local v = self:get(vehicle)
    v.target_mps = math.max(0, opts.target_mps)
    v.accel = opts.accel or v.accel
    v.brake = opts.brake or v.brake
end

function World.set_speed(self: World, id: number, mps: number)
    local e = self:get(id)
    e.speed, e.target_mps = mps, mps
    self:sync()
end

function World.walk_to(self: World, ped: number, x: number, y: number, mps: number?)
    local p = self:get(ped)
    p.behavior, p.goal, p.pace = "walk_to", { x = x, y = y }, mps or 1.4
end

function World.follow(self: World, ped: number, other: number, mps: number?)
    local p = self:get(ped)
    p.behavior, p.other, p.pace = "follow", other, mps or 2.5
end

function World.flee(self: World, ped: number, other: number, mps: number?)
    local p = self:get(ped)
    p.behavior, p.other, p.pace = "flee", other, mps or 5
end

function World.remove(self: World, id: number)
    local e = self:get(id)
    e.exists = false
    for _, other in self.entities do
        if other.vehicle == id then
            other.vehicle, other.seat = nil, nil
        end
    end
    self:sync()
end

function World.focus(self: World, id: number?)
    self.focused = id
    self:sync()
end

function World.distance(self: World, a: number, b: number): number
    local ea, eb = self:get(a), self:get(b)
    return math.sqrt((ea.x - eb.x) ^ 2 + (ea.y - eb.y) ^ 2 + (ea.z - eb.z) ^ 2)
end

local function update_ped_goal(self: World, p: Entity)
    if p.behavior == "walk_to" and p.goal then
        local dx, dy = p.goal.x - p.x, p.goal.y - p.y
        if dx * dx + dy * dy < 0.25 then
            p.behavior, p.goal, p.pace = "idle", nil, 0
        else
            p.heading = heading_towards(p, p.goal.x, p.goal.y)
        end
    elseif (p.behavior == "follow" or p.behavior == "flee") and p.other then
        local o = self.entities[p.other]
        if o == nil or not o.exists then
            p.behavior, p.other, p.pace = "idle", nil, 0
        else
            local towards = heading_towards(p, o.x, o.y)
            if p.behavior == "follow" then
                p.heading = towards
                -- Followers stop about two metres away.
                if (o.x - p.x) ^ 2 + (o.y - p.y) ^ 2 < 4 then
                    p.speed, p.target_mps = 0, 0
                    return
                end
            else
                p.heading = (towards + 180) % 360
            end
        end
    else
        p.behavior, p.pace = "idle", 0
    end
    p.target_mps = p.pace
end

-- Moves everything forward by `seconds` without touching the fakes.
function World.step(self: World, seconds: number)
    self.time += seconds
    for _, e in self.entities do
        if not e.exists then
            continue
        end
        if e.kind == "ped" and e.vehicle then
            continue -- carried by the vehicle below
        end
        if e.kind == "ped" then
            update_ped_goal(self, e)
        end
        e.speed = approach(e.speed, e.target_mps, e.accel, e.brake, seconds)
        local rad = math.rad(e.heading)
        e.x += -math.sin(rad) * e.speed * seconds
        e.y += math.cos(rad) * e.speed * seconds
    end
    for _, e in self.entities do
        if e.kind == "ped" and e.vehicle then
            local v = self.entities[e.vehicle]
            e.x, e.y, e.z, e.heading, e.speed = v.x, v.y, v.z, v.heading, v.speed
        end
    end
end

-- Pushes the current state into the natives the mod reads.
function World.sync(self: World)
    local player = if self.player then self.entities[self.player] else nil
    local alive = player ~= nil and player.exists
    local ride = if alive and player and player.vehicle then self.entities[player.vehicle] else nil
    T.fake("PLAYER::PLAYER_PED_ID", "h", if alive and player then player.id else 0)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", if ride then ride.id else 0)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", ride ~= nil)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h", if ride then (self:driver_of(ride.id) or 0) else 0)
    T.fake("ENTITY::IS_ENTITY_A_VEHICLE", "b", ride ~= nil)

    local focus = if self.focused then self.entities[self.focused] else (ride or player)
    if focus and focus.exists then
        T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
        T.fake("ENTITY::GET_ENTITY_SPEED", "f32", focus.speed)
        T.fake("ENTITY::GET_ENTITY_COORDS", "v3", focus.x, focus.y, focus.z)
        T.fake("ENTITY::GET_ENTITY_HEADING", "f32", focus.heading)
        T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", focus.health)
        T.fake("ENTITY::IS_ENTITY_DEAD", "b", focus.health <= 0)
    else
        T.fake("ENTITY::DOES_ENTITY_EXIST", "b", false)
        T.fake("ENTITY::GET_ENTITY_SPEED", "f32", 0)
    end
end

-- Lets `ms` of game time pass in steps, moving the world and updating the fakes each step,
-- while the mod's scripts keep ticking.
function World.run(self: World, ms: number, step_ms: number?)
    local step = step_ms or 100
    local left = ms
    while left > 0 do
        local chunk = math.min(step, left)
        self:step(chunk / 1000)
        self:sync()
        T.wait(chunk)
        left -= chunk
    end
end

return Sim
