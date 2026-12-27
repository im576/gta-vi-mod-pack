--!strict
-- How well each stranger knows the player this session. A yes moves them one step closer. Two
-- noes in all, or anything rude, and they aren't interested for good. Game-independent.
export type Stage = number -- 0 stranger, 1 friendly, 2 receptive
type Entry = { stage: Stage, noes: number, over: boolean, wait: number }
export type Rapport = { people: { [string]: Entry } }

local Rapport = {}

Rapport.STRANGER, Rapport.FRIENDLY, Rapport.RECEPTIVE = 0, 1, 2
Rapport.NAMES = { [0] = "STRANGER", [1] = "FRIENDLY", [2] = "RECEPTIVE" }
local NOES = 2
local WAIT = 3 -- seconds before another try can work

function Rapport.new(): Rapport
    return { people = {} }
end

local function entry(rapport: Rapport, ped: string): Entry
    local known = rapport.people[ped]
    if known == nil then
        known = { stage = 0, noes = 0, over = false, wait = 0 }
        rapport.people[ped] = known
    end
    return known
end

function Rapport.stage(rapport: Rapport, ped: string): Stage
    local known = rapport.people[ped]
    return if known and not known.over then known.stage else 0
end

function Rapport.over(rapport: Rapport, ped: string): boolean
    local known = rapport.people[ped]
    return known ~= nil and known.over
end

function Rapport.name(rapport: Rapport, ped: string): string
    return if Rapport.over(rapport, ped) then "NOT INTERESTED" else Rapport.NAMES[Rapport.stage(rapport, ped)]
end

-- "yes" moves them a step closer, "no" counts against the player, "over" means they said no for
-- good, "wait" that it was too soon to ask again. `roll` is 0 to 1 and `chance` how often it works.
function Rapport.ask(rapport: Rapport, ped: string, chance: number, roll: number): "yes" | "no" | "over" | "wait"
    local known = entry(rapport, ped)
    if known.over then
        return "over"
    elseif known.wait > 0 then
        return "wait"
    end
    known.wait = WAIT
    if roll < chance then
        known.stage = math.min(Rapport.RECEPTIVE, known.stage + 1)
        return "yes"
    end
    known.noes += 1
    if known.noes >= NOES then
        known.over = true
        known.stage = 0
        return "over"
    end
    return "no"
end

-- Something rude or frightening happened: nothing brings them round again.
function Rapport.spoil(rapport: Rapport, ped: string)
    local known = entry(rapport, ped)
    known.over = true
    known.stage = 0
end

function Rapport.tick(rapport: Rapport, dt: number)
    for _, known in rapport.people do
        known.wait = math.max(0, known.wait - dt)
    end
end

return Rapport
