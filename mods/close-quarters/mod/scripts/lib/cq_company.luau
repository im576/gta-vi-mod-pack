--!strict
-- A stranger who is spending time with the player, holding hands or walking along. The story's
-- partner isn't handled here: the game does that itself. `game` is cq_game, or a fake.
local People = require("cq_people")

export type Company = {
    game: any,
    ped: string?,
    kind: "hands" | "follow",
    joined: boolean, -- the hands really touch
    apart: number, -- seconds they haven't
    since: number, -- seconds since they were last asked
    look_in: number,
    running: boolean,
}

local Company = {}

local EVERY = 0.25
local TOUCH, AWAY = 0.25, 4 -- metres
local ASK_AGAIN, AT_LEAST = 2, 4 -- seconds
local LOST = { hands = 12, follow = 30 }
local RUNS = 2.2

function Company.new(game: any): Company
    return { game = game, ped = nil, kind = "hands", joined = false, apart = 0, since = 0, look_in = 0, running = false }
end

local function ask(company: Company, player: string, again: boolean)
    local ped = company.ped :: string
    company.since, company.apart = 0, 0
    if company.kind == "follow" then
        company.game.follow(ped, player, company.running)
    elseif again then
        company.game.walk_together(ped, player)
    else
        company.game.hold_hands(ped, player)
    end
end

-- Lets them go. `calm` sends them on their way; without it the game already has them running.
function Company.drop(company: Company, player: string, calm: boolean)
    local ped = company.ped
    if ped == nil then
        return
    end
    company.ped, company.joined = nil, false
    company.game.let_go(ped, player)
    company.game.calm(ped, false)
    if calm then
        company.game.wander(ped)
    end
end

function Company.take(company: Company, player: string, ped: string, kind: "hands" | "follow")
    if company.ped and company.ped ~= ped then
        Company.drop(company, player, true)
    elseif company.ped == ped and company.kind == "hands" and kind == "follow" then
        company.game.let_go(ped, player)
    end
    company.ped, company.kind, company.joined, company.running = ped, kind, false, false
    company.game.calm(ped, true)
    ask(company, player, false)
end

-- After a scene: back to walking together.
function Company.resume(company: Company, player: string)
    if company.ped then
        ask(company, player, false)
    end
end

-- Answers why they are gone, when they are.
function Company.tick(company: Company, dt: number, player: string, me: People.Person, them: People.Person?): string?
    local ped = company.ped
    if ped == nil then
        return nil
    end
    company.since += dt
    company.look_in -= dt
    if company.look_in > 0 then
        return nil
    end
    company.look_in = EVERY
    if them == nil or not People.able(them) then
        Company.drop(company, player, false)
        return "gone"
    end
    local away = People.distance(me, them)
    if away > LOST[company.kind] then
        Company.drop(company, player, true)
        return "lost"
    elseif company.kind == "follow" then
        local running = me.speed > RUNS
        if running ~= company.running then
            company.running = running
            ask(company, player, true)
        end
        return nil
    end
    company.joined = away < 1.6 and company.game.hands_apart(player, ped) < TOUCH
    if company.joined then
        company.apart = 0
        return nil
    end
    company.apart += EVERY
    if (company.apart >= ASK_AGAIN or away > AWAY) and company.since >= AT_LEAST then
        ask(company, player, true)
    end
    return nil
end

return Company
