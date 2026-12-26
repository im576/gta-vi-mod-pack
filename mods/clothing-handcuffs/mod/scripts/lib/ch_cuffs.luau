--!strict
-- The handcuffs: up to three pairs, one of them in the melee slot, putting a pair on and taking
-- it off, and guiding or lifting someone who wears it. A pair is used up only once the game says
-- the person is cuffed. It never comes back by itself: freeing them leaves it on the ground, and
-- a wearer who is gone took it along. Game-independent.
local Locker = require("ch_locker")
local People = require("ch_people")

export type Acts = {
    ready: () -> boolean, -- the handcuffs exist as a weapon
    has: (player: string) -> boolean?, -- in the melee slot; nil when that can't be read
    in_hand: (player: string) -> boolean,
    give: (player: string) -> (),
    take: (player: string) -> (),
    cuff: (ped: string, forced: boolean) -> (), -- they aren't told to stand: that could undo it
    uncuff: (ped: string) -> (),
    follow: (ped: string, player: string, run: boolean) -> (),
    stand: (ped: string) -> (),
    release: (ped: string, player: string) -> (),
    sees: (player: string, ped: string) -> boolean,
    lift: (player: string, ped: string) -> boolean, -- true once the lift was asked for
    put_down: (player: string, ped: string) -> (),
}
export type Event = "cuffed" | "cuff_failed" | "uncuffed" | "uncuff_failed" | "lifted" | "lift_failed"
    | "dropped" | "no_room"
type Job = { kind: "cuff" | "uncuff" | "lift", id: string, ped: string, left: number, forced: boolean, asked: boolean }
type Walk = { id: string, ped: string, moving: boolean, run: boolean, look_in: number, clear: boolean }
type Holder = { ped: string, gone: number, up_for: number } -- up_for: seconds on their feet, unguided
export type Cuffs = {
    acts: Acts,
    backend: Locker.Backend,
    person: (ped: string) -> People.Person?,
    on: (event: Event, ped: string) -> (),
    log: (string) -> (),
    generation: number?,
    count: number, -- pairs the player carries, the one in the slot included
    saved: number, -- how many the story save says
    synced: boolean, -- the slot was read since the load
    player: string?, -- whose slot it is; both characters share the pairs
    held: boolean, -- the slot had a pair when it was last read
    missing: number, -- seconds since that pair went without the mod taking it
    out: { [string]: Holder }, -- people wearing the player's pairs
    take_due: boolean, -- the last pair was used, so the slot must be emptied
    slot_in: number,
    give_in: number,
    tries: number, -- how often the game was asked for the change that is due
    job: Job?,
    walk: Walk?,
    landing: { ped: string, left: number }?,
}

local Cuffs = {}

Cuffs.BLOB = "clothing-handcuffs.cuffs"
Cuffs.FOLLOW_REACH = 7 -- farther than this and they are left where they stand
Cuffs.MOST = 3
local CUFF_SECONDS = 1
local LIFT_SECONDS = 4
local SLOT_SECONDS = 0.5
local LOST_SECONDS = 2
local SLOT_TRIES = 6
local SLOW_SECONDS = 15 -- between tries once the slot turned out to be full
local SLOW_TRIES = 10
local STAND_SECONDS = 1.5 -- the game's own cuffing or getting up ends first
local GONE_SECONDS = 5
local CLOSE = 1.6
local RUN_SPEED = 2.4

function Cuffs.new(acts: Acts, backend: Locker.Backend, person: (string) -> People.Person?,
    on: (Event, string) -> (), log: (string) -> ()): Cuffs
    return {
        acts = acts, backend = backend, person = person, on = on, log = log,
        generation = nil, count = 0, saved = 0, synced = false, player = nil, held = false, missing = 0,
        out = {}, take_due = false, slot_in = 0, give_in = 0, tries = 0,
        job = nil, walk = nil, landing = nil,
    }
end

-- Called from the first tick on: the game only reads what was asked for before a story loads.
function Cuffs.watch(cuffs: Cuffs)
    local ok, generation, payload, _why = pcall(cuffs.backend.get, Cuffs.BLOB)
    if ok and type(generation) == "number" and generation ~= cuffs.generation then
        cuffs.generation = generation
        local count = tonumber(string.match(payload or "", "^CHC1 (%d+)$"))
        cuffs.saved = math.min(count or 0, Cuffs.MOST)
        cuffs.count = cuffs.saved
        cuffs.synced, cuffs.held, cuffs.missing = false, false, 0
        cuffs.take_due, cuffs.tries, cuffs.give_in = false, 0, 0
        cuffs.out, cuffs.job, cuffs.walk, cuffs.landing = {}, nil, nil, nil
    end
end

function Cuffs.busy(cuffs: Cuffs): boolean
    return cuffs.job ~= nil
end

local function start(cuffs: Cuffs, kind: "cuff" | "uncuff" | "lift", id: string, ped: string, seconds: number)
    cuffs.job = { kind = kind, id = id, ped = ped, left = seconds, forced = false, asked = false }
end

function Cuffs.put_on(cuffs: Cuffs, id: string, ped: string)
    if cuffs.job == nil then
        start(cuffs, "cuff", id, ped, CUFF_SECONDS)
        cuffs.acts.cuff(ped, false)
    end
end

function Cuffs.take_off(cuffs: Cuffs, id: string, ped: string)
    if cuffs.job == nil then
        cuffs.walk = nil
        start(cuffs, "uncuff", id, ped, CUFF_SECONDS)
        cuffs.acts.uncuff(ped)
    end
end

function Cuffs.lift(cuffs: Cuffs, id: string, ped: string)
    if cuffs.job == nil then
        cuffs.walk = nil
        start(cuffs, "lift", id, ped, LIFT_SECONDS)
    end
end

function Cuffs.toggle_walk(cuffs: Cuffs, id: string, ped: string)
    if cuffs.job then
        return
    elseif cuffs.walk then
        cuffs.acts.stand(cuffs.walk.ped)
        cuffs.walk = nil
    else
        cuffs.walk = { id = id, ped = ped, moving = false, run = false, look_in = 0, clear = true }
    end
end

local function tick_job(cuffs: Cuffs, dt: number, player: string, carried: string?)
    local job = cuffs.job
    if job == nil then
        return
    end
    job.left -= dt
    local person = cuffs.person(job.ped)
    if person == nil then
        cuffs.job = nil
    elseif job.kind == "cuff" then
        if person.cuffed then
            cuffs.job = nil
            cuffs.out[job.id] = { ped = job.ped, gone = 0, up_for = 0 }
            cuffs.count = math.max(cuffs.count - 1, 0)
            if cuffs.count == 0 then
                cuffs.take_due, cuffs.held = true, false
                cuffs.slot_in, cuffs.tries = 0, 0
            end
            cuffs.on("cuffed", job.ped)
        elseif job.left <= 0 and not job.forced and not person.dead then
            job.forced, job.left = true, CUFF_SECONDS
            cuffs.acts.cuff(job.ped, true)
        elseif job.left <= 0 then
            cuffs.job = nil
            cuffs.acts.uncuff(job.ped) -- so it can't close later, with the pair still in the slot
            if People.awake(person) then
                cuffs.acts.release(job.ped, player)
            end
            cuffs.on("cuff_failed", job.ped)
        end
    elseif job.kind == "uncuff" then
        if not person.cuffed then
            cuffs.job = nil
            if cuffs.out[job.id] then
                cuffs.out[job.id] = nil
                cuffs.on("dropped", job.ped)
            end
            if People.awake(person) then
                cuffs.acts.release(job.ped, player)
            end
            cuffs.on("uncuffed", job.ped)
        elseif job.left <= 0 then
            cuffs.job = nil
            cuffs.on("uncuff_failed", job.ped)
        end
    elseif carried == job.ped then
        cuffs.job = nil
        cuffs.on("lifted", job.ped)
    elseif job.left <= 0 or not (person.cuffed and People.awake(person)) then
        cuffs.job = nil
        cuffs.acts.stand(job.ped)
        cuffs.on("lift_failed", job.ped)
    elseif not job.asked then
        job.asked = cuffs.acts.lift(player, job.ped)
    end
end

-- They keep up at the player's pace, plant their feet when the player stops, and wait at a
-- wall or a blocked doorway until the way is clear.
local function tick_walk(cuffs: Cuffs, dt: number, player: string, me: People.Person)
    local walk = cuffs.walk
    if walk == nil then
        return
    end
    local person = cuffs.person(walk.ped)
    if person == nil or not People.can_walk(person) then
        cuffs.walk = nil
        return
    end
    local away = People.distance(me, person)
    if away > Cuffs.FOLLOW_REACH then
        cuffs.walk = nil
        cuffs.acts.stand(walk.ped)
        return
    end
    walk.look_in -= dt
    if walk.look_in <= 0 then
        walk.look_in = 0.25
        walk.clear = cuffs.acts.sees(player, walk.ped)
    end
    local go = walk.clear and (away > CLOSE or me.speed > 0.3)
    local run = me.speed > RUN_SPEED
    if go and (not walk.moving or run ~= walk.run) then
        cuffs.acts.follow(walk.ped, player, run)
    elseif walk.moving and not go then
        cuffs.acts.stand(walk.ped)
    end
    walk.moving, walk.run = go, run
end

-- Whoever wears the player's pair stays where they are once they are up and nobody guides them,
-- also after waking up or being thrown. Someone who left the area took the pair along.
local function tick_holders(cuffs: Cuffs, dt: number)
    local walk, job = cuffs.walk, cuffs.job
    for id, holder in table.clone(cuffs.out) do
        local person = cuffs.person(holder.ped)
        holder.gone = if person then 0 else holder.gone + dt
        if holder.gone >= GONE_SECONDS then
            cuffs.out[id] = nil
        elseif person == nil or not People.can_walk(person) or (walk and walk.ped == holder.ped)
            or (job and job.ped == holder.ped) then
            holder.up_for = 0
        elseif holder.up_for < STAND_SECONDS then
            holder.up_for += dt
            if holder.up_for >= STAND_SECONDS then
                cuffs.acts.stand(holder.ped)
            end
        end
    end
end

local function save(cuffs: Cuffs)
    local generation = cuffs.generation
    if generation == nil or cuffs.count == cuffs.saved then
        return
    end
    local ok, saved, _why = pcall(cuffs.backend.set, Cuffs.BLOB, generation, "CHC1 " .. cuffs.count)
    if ok and saved == true then
        cuffs.saved = cuffs.count
    end
end

-- The player carries one melee weapon, so a full slot refuses the pair: say so once and try now
-- and then. Asking forever could pile up pairs somewhere out of sight.
local function try_give(cuffs: Cuffs, player: string)
    if cuffs.give_in > 0 then
        return
    end
    cuffs.tries += 1
    if cuffs.tries <= SLOT_TRIES + SLOW_TRIES then
        cuffs.acts.give(player)
    elseif cuffs.tries == SLOT_TRIES + SLOW_TRIES + 1 then
        cuffs.log("handcuffs: the game won't put the pair in the slot; trying again after a reload")
    end
    if cuffs.tries >= SLOT_TRIES then
        cuffs.give_in = SLOW_SECONDS
    end
    if cuffs.tries == SLOT_TRIES then
        cuffs.on("no_room", player)
    end
end

local function tick_slot(cuffs: Cuffs, dt: number, player: string)
    if player ~= cuffs.player then
        -- The other character. A pair in their slot from last time may have been used since.
        cuffs.take_due = cuffs.synced and cuffs.count == 0
        cuffs.player, cuffs.held, cuffs.missing = player, false, 0
        cuffs.slot_in, cuffs.give_in, cuffs.tries = 0, 0, 0
    end
    cuffs.slot_in -= dt
    cuffs.give_in -= dt
    if cuffs.slot_in > 0 or not cuffs.acts.ready() then
        return
    end
    cuffs.slot_in = SLOT_SECONDS
    local has = cuffs.acts.has(player)
    if has == nil then
        return
    end
    cuffs.synced = true
    if cuffs.take_due then
        if not has then
            cuffs.take_due, cuffs.tries = false, 0
        elseif cuffs.tries < SLOT_TRIES then
            cuffs.tries += 1
            cuffs.acts.take(player)
        else
            cuffs.take_due, cuffs.tries = false, 0 -- better a pair too many than a fight over the slot
            cuffs.log("handcuffs: the game won't take the pair out of the slot")
        end
    elseif has then
        cuffs.count = math.max(cuffs.count, 1) -- at 0, one the game itself put there
        cuffs.held, cuffs.missing, cuffs.tries = true, 0, 0
    elseif cuffs.count > 0 and cuffs.held then
        -- Dropped or swapped for another weapon: that pair is gone, and the next one takes its place.
        cuffs.missing += SLOT_SECONDS
        if cuffs.missing >= LOST_SECONDS then
            cuffs.count -= 1
            cuffs.held, cuffs.missing = false, 0
            cuffs.log("handcuffs: the pair in the slot is gone")
        end
    elseif cuffs.count > 0 then
        try_give(cuffs, player)
    end
    save(cuffs)
end

-- Gives a pair, for one picked up off the ground or a test setup.
function Cuffs.receive(cuffs: Cuffs)
    cuffs.count = math.min(cuffs.count + 1, Cuffs.MOST)
    if not cuffs.take_due then
        cuffs.slot_in, cuffs.give_in, cuffs.tries = 0, 0, 0
    end
end

function Cuffs.has_room(cuffs: Cuffs): boolean
    return cuffs.synced and cuffs.count < Cuffs.MOST
end

function Cuffs.in_hand(cuffs: Cuffs, player: string): boolean
    return cuffs.count > 0 and not cuffs.take_due and cuffs.job == nil and cuffs.acts.in_hand(player)
end

-- After a drop or a throw, for people the police cuffed as well: once they are on their feet,
-- they stay where they landed.
function Cuffs.landed(cuffs: Cuffs, ped: string)
    cuffs.landing = { ped = ped, left = 15 }
end

local function tick_landing(cuffs: Cuffs, dt: number)
    local landing = cuffs.landing
    if landing == nil then
        return
    end
    landing.left -= dt
    local person = cuffs.person(landing.ped)
    if person == nil or person.dead or not person.cuffed or landing.left <= 0 then
        cuffs.landing = nil
    elseif People.can_walk(person) then
        cuffs.landing = nil
        cuffs.acts.stand(landing.ped)
    end
end

function Cuffs.tick(cuffs: Cuffs, dt: number, player: string, me: People.Person, carried: string?)
    tick_job(cuffs, dt, player, carried)
    tick_walk(cuffs, dt, player, me)
    tick_landing(cuffs, dt)
    tick_holders(cuffs, dt)
    tick_slot(cuffs, dt, player)
end

return Cuffs
