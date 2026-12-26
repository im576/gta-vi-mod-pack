--!strict
-- Asks the native plugin what a person wears and to take pieces off, over VISE's event bus.
-- Replies normally arrive before the request returns. One that never comes is reported as a timeout.
local Garments = require("ch_garments")

export type WornReply = (pieces: { Garments.Piece }?, why: string?) -> ()
export type RemoveReply = (ok: boolean, why: string?) -> ()
type Waiting = { left: number, reply: (any) -> () }
export type Body = { waiting: { [string]: Waiting }, stop: () -> () }

local Body = {}

Body.WORN = "clothing_handcuffs:worn"
Body.REMOVE = "clothing_handcuffs:remove"
Body.REPLY = "clothing_handcuffs:reply"
local TIMEOUT = 1

-- Request ids never repeat, even across the copies of this library in different scripts.
local session = string.format("%d-", math.random(1, 1000000000))
local sent = 0

local function hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02X", string.byte(c))
    end))
end

function Body.new(): Body
    local waiting: { [string]: Waiting } = {}
    local subscription = vise.events.on(Body.REPLY, function(payload: any)
        local id = if type(payload) == "table" then payload.id else nil
        local entry = if type(id) == "string" then waiting[id] else nil
        if entry then
            waiting[id] = nil
            entry.reply(payload)
        end
    end)
    return {
        waiting = waiting,
        stop = function()
            vise.events.off(subscription)
        end,
    }
end

local function send(body: Body, event: string, payload: { [string]: any }, reply: (any) -> ())
    sent += 1
    local id = session .. sent
    payload.id = id
    body.waiting[id] = { left = TIMEOUT, reply = reply }
    vise.events.emit(event, payload)
end

function Body.tick(body: Body, dt: number)
    local late: { (any) -> () } = {}
    for id, entry in body.waiting do
        entry.left -= dt
        if entry.left <= 0 then
            body.waiting[id] = nil
            table.insert(late, entry.reply)
        end
    end
    for _, reply in late do
        reply({ ok = false, why = "the native plugin did not answer" })
    end
end

-- "ITEM CATEGORY KEY;" for each piece, KEY being 24 hex digits or "-".
function Body.parse(text: string): { Garments.Piece }
    local pieces: { Garments.Piece } = {}
    for item, category, key in string.gmatch(text, "(%x+) (%x+) ([%x%-]+);") do
        table.insert(pieces, { item = item, category = category :: string, key = key :: string })
    end
    return pieces
end

function Body.worn(body: Body, ped: string, reply: WornReply)
    send(body, Body.WORN, { ped = hex(ped) }, function(payload)
        if payload.ok == true and type(payload.pieces) == "string" then
            reply(Body.parse(payload.pieces), nil)
        else
            reply(nil, tostring(payload.why))
        end
    end)
end

function Body.remove(body: Body, ped: string, garments: { Garments.Garment }, reply: RemoveReply)
    local items = {}
    for _, garment in garments do
        table.insert(items, garment.item .. " " .. garment.category .. ";")
    end
    send(body, Body.REMOVE, { ped = hex(ped), items = table.concat(items) }, function(payload)
        reply(payload.ok == true, tostring(payload.why))
    end)
end

return Body
