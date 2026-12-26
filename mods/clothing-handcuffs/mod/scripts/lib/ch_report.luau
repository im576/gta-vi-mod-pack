--!strict
-- One log line about the player and one about the closest person, for testing in the game: when a
-- prompt is missing, these say why. Game-independent.
local Adults = require("ch_adults")
local Garments = require("ch_garments")
local People = require("ch_people")

local Report = {}

Report.SECONDS = 3

local function flags(person: any, names: { string }): string
    local set: { string } = {}
    for _, name in names do
        if person[name] then
            table.insert(set, name)
        end
    end
    return if #set > 0 then table.concat(set, " ") else "-"
end

function Report.player(pieces: { Garments.Piece }?, why: string?, ready: boolean, count: number, slot: boolean?,
    hand: boolean): string
    local clothes = if pieces then string.format("%d pieces, body %s", #pieces, if Garments.has_body(pieces) then "yes" else "no")
        else "clothes unreadable: " .. tostring(why)
    return string.format("you: %s; handcuffs %s, %d carried, slot %s, hand %s", clothes,
        if ready then "added" else "missing", count,
        tostring(slot), tostring(hand))
end

function Report.person(me: People.Person, person: People.Person): string
    local kind = Adults.kind(person.model)
    return string.format("closest: %.1f m, model %s %s, health %d/%d, kind %d, %s; clothes %s, cuff %s",
        People.distance(me, person), person.model,
        if kind == nil then "not on the list" elseif kind == "P" then "officer" else "adult",
        person.health, person.max_health, person.population or -1,
        flags(person, { "dead", "out_cold", "up", "active", "alarmed", "cuffed", "in_vehicle", "mission" }),
        if People.defenceless(person) then "yes" else "no", if People.can_cuff(me, person) then "yes" else "no")
end

return Report
