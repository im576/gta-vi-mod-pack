--!strict
-- Changes what someone wears through the game's outfit collections, the way VISE's
-- wardrobe_shop does: copy the ped's outfit, edit the copy, let the game load it, put it on.
-- The game builds the whole look again, which also brings back the parts of the body that
-- clothes were hiding. Call only inside vise.on_tick.
local Garments = require("ch_garments")

export type Reply = (ok: boolean, why: string?) -> ()
type Job = { ped: string, collection: number, left: number, reply: Reply }
export type Dress = { jobs: { [string]: Job } }

local Dress = {}

local LOAD_SECONDS = 5
local DEFAULT_LOOK = "44E21C90" -- wardrobe_shop's DEFAULT_OUTFIT_VARIANT
local MALE_BODY, FEMALE_BODY = "28B9713F", "F31883A7"

local function call(name: string, sig: string, ...: any): (boolean, any)
    return pcall(vise.native.call :: any, name, sig, ...)
end

local function release(collection: number)
    call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", collection)
end

function Dress.new(): Dress
    return { jobs = {} }
end

-- The item and its color variant as the one 64-bit number the game wants. The look key holds
-- both with the low byte first.
function Dress.pair(item: string, key: string): string
    local look = DEFAULT_LOOK
    if #key >= 16 then
        look = string.sub(key, 15, 16) .. string.sub(key, 13, 14) .. string.sub(key, 11, 12) .. string.sub(key, 9, 10)
    end
    return "0x" .. string.upper(look .. item)
end

function Dress.cancel(dress: Dress, ped: string)
    local job = dress.jobs[ped]
    if job then
        dress.jobs[ped] = nil
        release(job.collection)
        job.reply(false, "replaced by a newer change")
    end
end

local function edit(ped: string, collection: number, off: { Garments.Piece }, on: { Garments.Piece }): string?
    local copied, has_copy = call("MISC::_COPY_PED_BASE_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection)
    if not copied or has_copy ~= true then
        return "the game wouldn't copy the outfit"
    end
    for _, piece in off do
        call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEM", "u32,u32->b", collection, tonumber(piece.item, 16))
    end
    for _, piece in on do
        -- A dress pushes out the shirt and trousers it can't be worn with.
        call("MISC::_REMOVE_CONFLICTING_OUTFIT_COLLECTION_ITEMS", "i32,u64->", collection, Dress.pair(piece.item, piece.key))
        local ok, added = call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", collection, Dress.pair(piece.item, piece.key))
        if not ok or added ~= true then
            return "the game has no such piece for this body"
        end
    end
    local ok, loading = call("VISE::_LOAD_OUTFIT_COLLECTION", "u32->b", collection)
    return if ok and loading == true then nil else "the game wouldn't load the outfit"
end

-- Takes `off` off and puts `on` on, both possibly empty. Replaces a change still loading.
function Dress.change(dress: Dress, ped: string, off: { Garments.Piece }, on: { Garments.Piece }, reply: Reply)
    Dress.cancel(dress, ped)
    local ok, collection = call("MISC::_REQUEST_OUTFIT_COLLECTION", "->u32")
    if not ok or type(collection) ~= "number" or collection == 0 or collection % 65536 == 65535 then
        reply(false, "the game gave no outfit to edit")
        return
    end
    local why = edit(ped, collection, off, on)
    if why then
        release(collection)
        reply(false, why)
        return
    end
    dress.jobs[ped] = { ped = ped, collection = collection, left = LOAD_SECONDS, reply = reply }
end

-- Puts a matching body under the clothes of a model that has none.
function Dress.add_body(dress: Dress, ped: string, reply: Reply)
    local ok, male = call("PED::IS_PED_MALE", "h->b", ped)
    if not ok then
        reply(false, "can't tell which body matches")
        return
    end
    local item = if male == true then MALE_BODY else FEMALE_BODY
    local body: Garments.Piece = { item = item, category = "", key = "-" }
    Dress.change(dress, ped, {}, { body }, reply)
end

-- Keeps the player's new outfit after they are loaded again.
function Dress.keep(ped: string)
    local ok, character = call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
    if ok and type(character) == "number" and character ~= 0 then
        call("PERSCHAR::_SET_PERSCHAR_OUTFIT", "u32,u32->", character, 0)
    end
    call("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, 0)
end

local function ready(collection: number): any?
    local ok, look = call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "u32->h", collection)
    if not ok or look == nil or look == 0 then
        return nil
    end
    local asked, loaded = call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", look)
    return if asked and loaded == true then look else nil
end

function Dress.tick(dress: Dress, dt: number)
    for ped, job in table.clone(dress.jobs) do
        job.left -= dt
        local look = ready(job.collection)
        if look then
            dress.jobs[ped] = nil
            local ok, applied = call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, look, false)
            release(job.collection)
            job.reply(ok and applied ~= false, "the game wouldn't put the outfit on")
        elseif job.left <= 0 then
            dress.jobs[ped] = nil
            release(job.collection)
            job.reply(false, "the outfit took too long to load")
        end
    end
end

return Dress
