--!strict
-- The positions the mod can play and how they follow each other. Game-independent.
local Data = require("cq_book_data")

-- Two clips that belong together, how long they last, and their dictionary when it isn't the
-- position's own.
export type Move = { any }
export type Gap = { number } -- metres ahead, metres to the right, degrees turned
export type Position = {
    id: string,
    style: string,
    places: { string },
    roles: string, -- "mf": the first person is a man and the second a woman. "any": no difference
    dict: string,
    loop: Move,
    player: string?, -- only when the player is this one: "m" or "f"
    into: { Move }?,
    back: { Move }?,
    beats: { Move }?,
    leave: { Move }?,
    quick: { Move }?,
    finish: { Move }?,
    gap: Gap?, -- without a shared origin: where the second person stands from the first
    held: Gap?, -- the same, once the loop has started
}

local Book = {}

local ALL = (Data :: any) :: { Position }

local function fits(position: Position, place: string, me_male: boolean, them_male: boolean): boolean
    if table.find(position.places, place) == nil then
        return false
    elseif position.roles == "any" then
        return true
    end
    return me_male ~= them_male
        and (position.player == nil or (position.player == "m") == me_male)
end

local lists: { [string]: { Position } } = {}

-- Every position for this place and these two, in the order D-pad right goes through them.
-- Kept, because the prompt asks each tick.
function Book.list(place: string, me_male: boolean, them_male: boolean): { Position }
    local key = place .. (if me_male then "m" else "f") .. (if them_male then "m" else "f")
    if lists[key] then
        return lists[key]
    end
    local list: { Position } = {}
    for _, position in ALL do
        if fits(position, place, me_male, them_male) then
            table.insert(list, position)
        end
    end
    lists[key] = list
    return list
end

function Book.all(): { Position }
    return ALL
end

-- Where a scene starts: a favourite when there is one here, otherwise the opening of a style.
-- `roll` is 0 to 1.
function Book.start(list: { Position }, favourites: { [string]: boolean }, roll: number): number
    local liked: { number }, openings: { number } = {}, {}
    for i, position in list do
        if favourites[position.id] then
            table.insert(liked, i)
        end
        if i == 1 or list[i - 1].style ~= position.style then
            table.insert(openings, i)
        end
    end
    local from = if #liked > 0 then liked else openings
    return from[math.min(#from, math.floor(roll * #from) + 1)] or 1
end

-- The movements that lead from one position to another. Neighbours of the same style have their
-- own; anything else blends.
function Book.path(list: { Position }, from: number?, to: number): { Move }
    local target = list[to]
    if from == nil then
        return target.into or {}
    end
    local start = list[from]
    if start.style ~= target.style then
        return {}
    elseif to == from + 1 then
        return target.into or {}
    elseif to == from - 1 then
        return target.back or {}
    end
    return {}
end

function Book.step(list: { Position }, at: number, by: number): number
    return (at - 1 + by) % #list + 1
end

-- Whether the player takes the first part.
function Book.player_first(position: Position, me_male: boolean, swapped: boolean): boolean
    if position.roles == "mf" then
        return me_male
    end
    return not swapped
end

function Book.dict(position: Position, move: Move): string
    return move[4] or position.dict
end

return Book
