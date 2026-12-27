--!strict
-- Small corrections to where the two people are, set with Line Up. Positions of one style share
-- their origin, so a correction is remembered for the style and the kind of place. Game-independent.
-- `both` moves the pair, `them` only the second person: metres ahead, right and up, and degrees.
export type Shift = { ahead: number, side: number, up: number, turn: number }
export type Nudge = { both: Shift, them: Shift }

local Nudge = {}

local REACH, HEIGHT = 2.5, 1.5 -- metres either way

local function none(): Shift
    return { ahead = 0, side = 0, up = 0, turn = 0 }
end

function Nudge.new(): Nudge
    return { both = none(), them = none() }
end

function Nudge.key(style: string, place: string): string
    return style .. "/" .. place
end

function Nudge.copy(nudge: Nudge): Nudge
    return { both = table.clone(nudge.both), them = table.clone(nudge.them) }
end

function Nudge.is_none(nudge: Nudge): boolean
    for _, shift in { nudge.both, nudge.them } do
        if shift.ahead ~= 0 or shift.side ~= 0 or shift.up ~= 0 or shift.turn ~= 0 then
            return false
        end
    end
    return true
end

function Nudge.move(shift: Shift, ahead: number, side: number, up: number, turn: number)
    shift.ahead = math.clamp(shift.ahead + ahead, -REACH, REACH)
    shift.side = math.clamp(shift.side + side, -REACH, REACH)
    shift.up = math.clamp(shift.up + up, -HEIGHT, HEIGHT)
    shift.turn = (shift.turn + turn + 180) % 360 - 180
end

-- A point moved `ahead` and to the `side` of someone facing `heading` degrees.
function Nudge.from(x: number, y: number, heading: number, ahead: number, side: number): (number, number)
    local h = math.rad(heading)
    return x - math.sin(h) * ahead + math.cos(h) * side, y + math.cos(h) * ahead + math.sin(h) * side
end

-- Eight whole numbers: centimetres and degrees.
function Nudge.pack(nudge: Nudge): string
    local parts = {}
    for _, shift in { nudge.both, nudge.them } do
        for _, value in { shift.ahead * 100, shift.side * 100, shift.up * 100, shift.turn } do
            table.insert(parts, tostring(math.round(value)))
        end
    end
    return table.concat(parts, ",")
end

function Nudge.unpack(text: string): Nudge?
    local n: { number } = {}
    for part in string.gmatch(text, "[^,]+") do
        local value = tonumber(part)
        if value == nil or value ~= value or math.abs(value) > 360 then
            return nil
        end
        table.insert(n, value)
    end
    if #n ~= 8 then
        return nil
    end
    local nudge = Nudge.new()
    Nudge.move(nudge.both, n[1] / 100, n[2] / 100, n[3] / 100, n[4])
    Nudge.move(nudge.them, n[5] / 100, n[6] / 100, n[7] / 100, n[8])
    return nudge
end

return Nudge
