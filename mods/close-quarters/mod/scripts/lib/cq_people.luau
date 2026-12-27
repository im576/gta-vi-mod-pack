--!strict
-- Who a scene may be with, and when it has to stop. Every offer and every running scene goes
-- through here. Game-independent.
local Adults = require("mk_adults")

export type Person = {
    x: number, y: number, z: number, -- the hips, about a metre above the ground
    fx: number, fy: number, -- the way they face
    speed: number,
    health: number,
    max_health: number,
    dead: boolean,
    model: string,
    male: boolean,
    in_vehicle: boolean,
    cuffed: boolean,
    cold: boolean, -- knocked out
    ragdoll: boolean,
    down: boolean, -- lying on the ground or getting up
    alarmed: boolean, -- running away, fighting or frightened
    population: number,
    carried: boolean,
}

local People = {}

-- Jason and Lucia aren't in the crowds' list, so they are named here.
local PROTAGONISTS = { ["C2EF4E3028B7EF11"] = true, ["0D55AC9A19F4487A"] = true }
local WELL = 0.5 -- of full health
local HURT = 3 -- health lost since the scene began

function People.distance(a: Person, b: Person): number
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

-- Someone the mod may show anything for at all. Every child, story character and unknown model
-- fails here.
function People.adult(person: Person): boolean
    return PROTAGONISTS[person.model] == true or Adults.kind(person.model) ~= nil
end

function People.protagonist(person: Person): boolean
    return PROTAGONISTS[person.model] == true
end

-- An adult of the street who can be spoken to. The police only take a compliment.
function People.approachable(person: Person): boolean
    return People.able(person) and not People.protagonist(person)
        and person.population >= 1 and person.population <= 5
end

function People.police(person: Person): boolean
    return Adults.kind(person.model) == "P"
end

-- An adult who is well, free and calm: nobody cuffed, knocked out, hurt, frightened or dead can
-- agree to anything.
function People.able(person: Person): boolean
    return People.adult(person)
        and not person.dead
        and person.health > person.max_health * WELL
        and not person.in_vehicle
        and not person.cuffed
        and not person.cold
        and not person.ragdoll
        and not person.down
        and not person.alarmed
        and not person.carried
end

-- Why a running scene has to stop at once, or nil. Lying down is part of many scenes, so it
-- doesn't count here. `health` is what they had when it began.
function People.trouble(person: Person?, health: number): string?
    if person == nil then
        return "gone"
    elseif not People.adult(person) then
        return "not an adult"
    elseif person.dead then
        return "dead"
    elseif person.health < health - HURT then
        return "hurt"
    elseif person.ragdoll or person.cold then
        return "knocked down"
    elseif person.cuffed or person.carried then
        return "not free"
    elseif person.alarmed then
        return "alarmed"
    elseif person.in_vehicle then
        return "in a vehicle"
    end
    return nil
end

return People
