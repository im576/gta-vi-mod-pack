--!strict
-- Clothes in a scene: everything, underwear, nothing, and back. Clothing & Handcuffs does the
-- undressing and remembers what to put back on; this only asks it. Game-independent but for
-- VISE's event bus.
export type Look = "clothed" | "partial" | "nude"
type Waiting = { left: number, reply: (ok: boolean, why: string?) -> () }
export type Looks = { on: { [string]: Look }, waiting: { [string]: Waiting }, answered: boolean }

local Looks = {}

Looks.ASK = "clothing_handcuffs:look"
Looks.REPLY = "clothing_handcuffs:reply"
Looks.MISSING = "Undressing needs the Clothing & Handcuffs mod."
local NEXT: { [string]: Look } = { clothed = "partial", partial = "nude", nude = "clothed" }
Looks.LABELS = { clothed = "CLOTHED", partial = "UNDERWEAR", nude = "UNDRESSED" }
local TIMEOUT = 8 -- the game may take five seconds to build an outfit

local session = string.format("cq%d-", math.random(1, 1000000000))
local sent = 0

local function hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02X", string.byte(c))
    end))
end

function Looks.new(): Looks
    local looks: Looks = { on = {}, waiting = {}, answered = false }
    vise.events.on(Looks.REPLY, function(payload: any)
        local id = if type(payload) == "table" then payload.id else nil
        local waiting = if type(id) == "string" then looks.waiting[id] else nil
        if waiting then
            looks.waiting[id] = nil
            looks.answered = true
            waiting.reply(payload.ok == true, if payload.ok then nil else tostring(payload.why))
        end
    end)
    return looks
end

function Looks.get(looks: Looks, ped: string): Look
    return looks.on[ped] or "clothed"
end

function Looks.next(look: Look): Look
    return NEXT[look]
end

function Looks.busy(looks: Looks): boolean
    return next(looks.waiting) ~= nil
end

function Looks.set(looks: Looks, ped: string, look: Look, reply: (ok: boolean, why: string?) -> ())
    sent += 1
    local id = session .. sent
    looks.waiting[id] = {
        left = TIMEOUT,
        reply = function(ok, why)
            if ok then
                if look == "clothed" then
                    looks.on[ped] = nil
                else
                    looks.on[ped] = look
                end
            end
            reply(ok, why)
        end,
    }
    vise.events.emit(Looks.ASK, { id = id, ped = hex(ped), look = look })
end

function Looks.tick(looks: Looks, dt: number)
    local late: { Waiting } = {}
    for id, waiting in looks.waiting do
        waiting.left -= dt
        if waiting.left <= 0 then
            looks.waiting[id] = nil
            table.insert(late, waiting)
        end
    end
    for _, waiting in late do
        waiting.reply(false, if looks.answered then "It took too long to change." else Looks.MISSING)
    end
end

return Looks
