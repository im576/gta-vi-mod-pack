--!strict
-- Changes a whole outfit at once for another mod: everything on, underwear, or nothing. What
-- comes off is remembered and goes back on. The asking mod must have checked that the person
-- agrees; this only makes sure they are an adult and able to.
local Garments = require("ch_garments")
local People = require("ch_people")

type Reply = (ok: boolean, why: string?) -> ()
type Request = { id: string, ped: string, look: string }
export type Clothes = {
    worn: (ped: string, reply: (pieces: { Garments.Piece }?, why: string?) -> ()) -> (),
    change: (ped: string, off: { Garments.Piece }, on: { Garments.Piece }, reply: Reply) -> (),
    add_body: (ped: string, reply: Reply) -> (),
}
export type Look = {
    clothes: Clothes,
    person: (ped: string) -> People.Person?,
    asked: { Request },
    off: { [string]: { Garments.Piece } }, -- what each person has taken off
}

local Look = {}

Look.ASK = "clothing_handcuffs:look"
Look.REPLY = "clothing_handcuffs:reply"
local LOOKS = { clothed = true, partial = true, nude = true }
-- Jason and Lucia aren't in the crowds' list.
local PROTAGONISTS = { ["C2EF4E3028B7EF11"] = true, ["0D55AC9A19F4487A"] = true }

-- 32 hex digits to a handle.
local function handle(hex: any): string?
    if type(hex) ~= "string" or #hex ~= 32 or string.find(hex, "%X") then
        return nil
    end
    return (string.gsub(hex, "%x%x", function(pair)
        return string.char(tonumber(pair, 16) :: number)
    end))
end

function Look.new(clothes: Clothes, person: (ped: string) -> People.Person?): Look
    local look: Look = { clothes = clothes, person = person, asked = {}, off = {} }
    vise.events.on(Look.ASK, function(payload: any)
        local ped = if type(payload) == "table" then handle(payload.ped) else nil
        if ped and type(payload.id) == "string" and LOOKS[payload.look] then
            table.insert(look.asked, { id = payload.id, ped = ped, look = payload.look })
        end
    end)
    return look
end

local function refuse(person: People.Person?, look: string): string?
    if person == nil then
        return "nobody there"
    elseif not PROTAGONISTS[person.model] and not People.adult(person) then
        return "not an adult"
    elseif look ~= "clothed" and (person.cuffed or person.carried or not People.awake(person)) then
        return "they can't agree to that"
    end
    return nil
end

local function comes_off(garment: Garments.Garment, look: string): boolean
    return not garment.accessory and (look == "nude" or garment.region ~= "under")
end

local function dress(look: Look, ped: string, want: string, pieces: { Garments.Piece }, reply: Reply)
    local before: { Garments.Piece } = look.off[ped] or {}
    local off: { Garments.Piece }, on: { Garments.Piece }, now: { Garments.Piece } = {}, {}, {}
    for _, garment in Garments.list(pieces) do
        if want ~= "clothed" and comes_off(garment, want) then
            table.insert(off, garment)
            table.insert(now, { item = garment.item, category = garment.category, key = garment.key })
        end
    end
    for _, piece in before do
        if want == "clothed" then
            table.insert(on, piece)
        else
            table.insert(now, piece)
        end
    end
    if #off == 0 and #on == 0 then
        reply(true)
        return
    end
    look.clothes.change(ped, off, on, function(ok, why)
        if ok then
            look.off[ped] = if #now > 0 then now else nil :: any
        end
        reply(ok, why)
    end)
end

local function answer(look: Look, request: Request)
    local ped, want = request.ped, request.look
    local function reply(ok: boolean, why: string?)
        vise.events.emit(Look.REPLY, { id = request.id, ok = ok, why = why })
    end
    local no = refuse(look.person(ped), want)
    if no then
        reply(false, no)
        return
    end
    look.clothes.worn(ped, function(pieces, why)
        if pieces == nil then
            reply(false, why)
        elseif want == "clothed" or Garments.has_body(pieces) then
            dress(look, ped, want, pieces, reply)
        else
            look.clothes.add_body(ped, function(ok, problem)
                if not ok then
                    reply(false, problem)
                    return
                end
                look.clothes.worn(ped, function(bodied, still)
                    if bodied and Garments.has_body(bodied) then
                        dress(look, ped, want, bodied, reply)
                    else
                        reply(false, still or "there is no body under these clothes")
                    end
                end)
            end)
        end
    end)
end

function Look.tick(look: Look)
    local asked = look.asked
    look.asked = {}
    for _, request in asked do
        answer(look, request)
    end
end

return Look
