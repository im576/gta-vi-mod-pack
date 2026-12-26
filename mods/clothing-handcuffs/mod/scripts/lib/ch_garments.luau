--!strict
-- What a person is wearing, which pieces can be taken now, and which D-pad arrow each one gets.
-- Game-independent.
local Categories = require("ch_categories")
local Names = require("ch_garment_names")

export type Piece = { item: string, category: string, key: string }
export type Garment = {
    id: string, -- item and look: two people wearing the same shirt in the same color match
    item: string,
    category: string,
    key: string,
    region: string,
    layer: number,
    accessory: boolean,
    label: string, -- "BLACK SHIRT", for the prompt
    name: string,
    color: string,
}
export type Slots = { [string]: Garment }

local Garments = {}

Garments.ARROWS = { "up", "right", "down", "left" }

local ORDER = { upper = 1, legs = 2, under = 3, feet = 4, extra = 5 }
local HOME = { upper = "up", legs = "right", under = "down", feet = "left" }

-- The two halves of the body under the clothes. Without both, taking clothes would leave a hole.
local BODY_TOP = { ["34596CE1"] = true, ["3817131D"] = true } -- basetops, bodyuppers
local BODY_BOTTOM = { ["4E347DC1"] = true, ["44925BFD"] = true } -- basebottoms, bodylowers

local function sentence(label: string): string
    return string.sub(label, 1, 1) .. string.lower(string.sub(label, 2))
end

function Garments.has_body(pieces: { Piece }): boolean
    local top, bottom = false, false
    for _, piece in pieces do
        top = top or BODY_TOP[piece.category] == true
        bottom = bottom or BODY_BOTTOM[piece.category] == true
    end
    return top and bottom
end

local function describe(piece: Piece): Garment?
    local category = Categories[piece.category]
    if category == nil or piece.item == "00000000" then
        return nil
    end
    local name, color = Names.find(piece.item)
    local label = category.label
    if color and #color <= 12 and string.match(color, "^%a+ ?%a*$") then
        label = string.upper(color) .. " " .. label
    end
    return {
        id = piece.item .. ":" .. piece.key,
        item = piece.item,
        category = piece.category,
        key = piece.key,
        region = category.region,
        layer = category.layer,
        accessory = category.accessory,
        label = label,
        name = name or sentence(category.label),
        color = color or "",
    }
end

-- Every garment that may be taken from this person, in prompt order.
function Garments.list(pieces: { Piece }): { Garment }
    local body = Garments.has_body(pieces)
    local seen: { [string]: boolean } = {}
    local list: { Garment } = {}
    for _, piece in pieces do
        local garment = describe(piece)
        if garment and not seen[garment.id] and (body or garment.accessory) then
            seen[garment.id] = true
            table.insert(list, garment)
        end
    end
    table.sort(list, function(a, b)
        if a.region ~= b.region then
            return ORDER[a.region] < ORDER[b.region]
        elseif a.layer ~= b.layer then
            return a.layer > b.layer
        end
        return a.id < b.id
    end)
    return list
end

-- A shirt waits for the jacket over it, and socks wait for shoes.
local function covered(garment: Garment, list: { Garment }): boolean
    for _, other in list do
        if other.region == garment.region and other.layer > garment.layer then
            return true
        end
    end
    return false
end

-- Up to four garments on the arrows. A garment keeps its arrow until it is taken.
function Garments.assign(list: { Garment }, before: Slots?): Slots
    local open: { Garment } = {}
    local by_id: { [string]: Garment } = {}
    for _, garment in list do
        if not covered(garment, list) then
            table.insert(open, garment)
            by_id[garment.id] = garment
        end
    end
    local slots: Slots = {}
    local placed: { [string]: boolean } = {}
    for arrow, old in before or {} :: Slots do
        local garment = by_id[old.id]
        if garment then
            slots[arrow] = garment
            placed[garment.id] = true
        end
    end
    for _, garment in open do
        if placed[garment.id] then
            continue
        end
        local home = HOME[garment.region]
        if home and slots[home] == nil then
            slots[home] = garment
            continue
        end
        for _, arrow in Garments.ARROWS do
            if slots[arrow] == nil then
                slots[arrow] = garment
                break
            end
        end
    end
    return slots
end

-- "Black shirt added to locker", "4 items taken"
function Garments.taken_text(garments: { Garment }, kept: boolean): string
    local what = if #garments == 1 then sentence(garments[1].label) else #garments .. " items"
    return what .. (if kept then " added to locker" else " taken")
end

-- Whether a piece like this garment is among the ones worn.
function Garments.wears(pieces: { Piece }, garment: Garment): boolean
    for _, piece in pieces do
        if piece.item == garment.item and piece.category == garment.category then
            return true
        end
    end
    return false
end

return Garments
