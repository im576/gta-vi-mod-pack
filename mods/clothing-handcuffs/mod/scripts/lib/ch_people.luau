--!strict
-- Who a person is right now and what may be done with them. Game-independent.
-- Everything starts with `adult`: anyone who isn't on the adult list is never offered a prompt.
local Adults = require("mk_adults")

export type Person = {
    x: number, y: number, z: number,
    fx: number, fy: number, -- the way they face
    speed: number, -- metres per second
    health: number, max_health: number,
    dead: boolean,
    model: string, -- 16 hex digits
    in_vehicle: boolean,
    cuffed: boolean,
    out_cold: boolean, -- the game says they are knocked out
    up: boolean, -- on their own feet
    active: boolean, -- getting up, running away or walking off
    alarmed: boolean,
    mission: boolean, -- part of a mission or a scene, not of the street
    population: number?, -- the game's number for that, for the report
    carried: boolean, -- on the player's shoulder
}

local People = {}

People.DOWN_HEALTH = 20 -- knocked-down people are left at 6 to 10 without another sign
local BEHIND = 0.35 -- how far into their back half the player must stand

function People.adult(person: Person): boolean
    return Adults.kind(person.model) ~= nil
end

function People.officer(person: Person): boolean
    return Adults.kind(person.model) == "P"
end

-- Alive but unconscious.
function People.asleep(person: Person): boolean
    if person.dead then
        return false
    elseif person.out_cold then
        return true
    end
    local low = person.health <= People.DOWN_HEALTH and person.max_health > People.DOWN_HEALTH * 3
    local walking = person.up and person.speed > 0.8
    return low and not person.active and not walking and not (person.cuffed and (person.up or person.carried))
end

function People.awake(person: Person): boolean
    return not person.dead and not People.asleep(person)
end

-- Dead, or as good as: the game leaves many people it killed at a little health, not marked dead.
function People.killed(person: Person): boolean
    return person.dead or (person.health <= People.DOWN_HEALTH and People.asleep(person))
end

-- Dead, unconscious, cuffed or on the player's shoulder. Hands up doesn't count.
function People.defenceless(person: Person): boolean
    return People.adult(person) and not person.in_vehicle
        and (person.dead or person.cuffed or person.carried or People.asleep(person))
end

function People.distance(a: Person, b: Person): number
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function behind(me: Person, person: Person): boolean
    local dx, dy = me.x - person.x, me.y - person.y
    local away = math.sqrt(dx * dx + dy * dy)
    return away > 0.01 and (dx * person.fx + dy * person.fy) / away < -BEHIND
end

-- Someone unconscious from any side, or someone calm from behind.
function People.can_cuff(me: Person, person: Person): boolean
    if not People.adult(person) or person.dead or person.cuffed or person.carried
        or person.in_vehicle or person.mission then
        return false
    end
    return People.asleep(person)
        or (person.up and not person.active and not person.alarmed and behind(me, person))
end

function People.can_uncuff(person: Person): boolean
    return People.adult(person) and person.cuffed and not person.carried
        and not person.in_vehicle and not person.mission
end

-- Cuffed, awake and on their feet: Walk, and the mod's own Pick Up.
function People.can_walk(person: Person): boolean
    return People.can_uncuff(person) and person.up and People.awake(person)
end

return People
