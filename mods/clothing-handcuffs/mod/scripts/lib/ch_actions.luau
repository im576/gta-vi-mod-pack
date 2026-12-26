--!strict
-- The game side of the handcuffs: the item itself, cuffing, walking, lifting and speaking.
-- Call only inside vise.on_tick.
-- Most of these natives are not proven by VISE; docs/clothing-handcuffs/build-notes.md lists what to check in game.
local Cuffs = require("ch_cuffs")
local Reactions = require("ch_reactions")

local Actions = {}

local NAME = "weapon_melee_ch_handcuffs"
local SPEC = "weaponspec_melee_ch_handcuffs_default"
local TEMPLATE = "weaponspec_melee_machete_default"
local REMOVED = 0x8F86DE4F -- the reason the game gives when it removes a weapon itself
local FOREVER = -1
local LINE_MS = 2500

local function call(name: string, sig: string, ...: any): (boolean, any)
    return pcall(vise.native.call :: any, name, sig, ...)
end

local item: { weapon_hash: number, item_hash: number }? = nil
local refused = false

-- Registers the handcuffs once the game's weapon list is there.
local function ready(): boolean
    if item or refused then
        return item ~= nil
    end
    local can, yes = pcall(vise.weapon.can_register)
    if not can or yes ~= true then
        return false
    end
    local ran, ok, info = pcall(vise.weapon.register :: any, {
        name = NAME, spec = SPEC, template = TEMPLATE, label = "Handcuffs", icon = false, droppable = true,
    })
    if ran and ok == true and type(info) == "table" then
        item = info :: any
    else
        refused = true
        vise.log("Clothing: the handcuffs couldn't be added: " .. tostring(if ran then info else ok))
    end
    return item ~= nil
end

local function has(ped: string): boolean?
    if item == nil then
        return nil
    end
    local ok, yes = call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", ped, item.weapon_hash, 0, false)
    local asked, carrying = call("WEAPON::IS_PED_CARRYING_WEAPON", "h,u32->b", ped, item.weapon_hash)
    return if ok or asked then (ok and yes == true) or (asked and carrying == true) else nil
end

local function in_hand(ped: string): boolean
    if item == nil then
        return false
    end
    local out = buffer.create(16)
    local ok, armed = call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, out, 0, false)
    return ok and armed == true and buffer.readu32(out, 0) == item.weapon_hash
end

local function hold(ped: string)
    if item then
        call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, item.weapon_hash, true, 0, false, false, 0)
    end
end

local give_said: string? = nil

-- The game puts it in the slot a few frames later, or not at all when the slot is taken.
local function give(ped: string)
    if item then
        local ok, answer = call("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", ped, item.item_hash, 1)
        local text = (if ok then "answered " else "failed: ") .. tostring(answer)
        if text ~= give_said then
            give_said = text
            vise.log("Clothing: giving the handcuffs " .. text)
        end
    end
end

-- Takes the pair out of the player's hand. Removal goes by the held weapon's own id, so the
-- handcuffs are put in hand first when they were swapped away.
local function take(ped: string)
    if not in_hand(ped) then
        hold(ped)
        return
    end
    local guid = buffer.create(32) -- 16 bytes and room to spare; the database lists its address as a u64
    local ok, got = call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", ped, guid)
    if ok and got == true then
        call("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", "h,buf,u32->i32", ped, guid, REMOVED)
    end
end

local function stand(ped: string)
    call("TASK::TASK_STAND_STILL", "h,i32->", ped, FOREVER)
end

local carry_asked: number? = nil

Actions.cuffs = {
    ready = ready,
    has = has,
    in_hand = in_hand,
    give = give,
    take = take,
    cuff = function(ped: string, forced: boolean)
        if forced then
            call("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", ped, true, false)
        else
            call("TASK::_CUFF_PED", "h->", ped)
        end
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    end,
    uncuff = function(ped: string)
        call("TASK::UNCUFF_PED", "h->", ped)
        call("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", ped, false, false)
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
    end,
    -- Beside the player and a little ahead, where a guiding hand would hold them.
    follow = function(ped: string, player: string, run: boolean)
        call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->",
            ped, player, 0.6, 0.35, 0, if run then 2 else 1, FOREVER, 0.4, true, false, false, false, false)
    end,
    stand = stand,
    release = function(ped: string, _player: string)
        call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
        call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", ped, 10, 10)
    end,
    sees = function(player: string, ped: string): boolean
        local ok, clear = call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, ped, true, false)
        return not ok or clear == true
    end,
    lift = function(player: string, ped: string): boolean
        local ok, config = call("ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG", "h,i32->u32", ped, 0)
        if not ok or type(config) ~= "number" or config == 0 then
            return false
        end
        if carry_asked ~= config then
            carry_asked = config
            call("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", config, ped)
        end
        local asked, loaded = call("TASK::_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED", "u32,h->b", config, ped)
        if not asked or loaded ~= true then
            return false
        end
        carry_asked = nil
        call("TASK::TASK_CARRIABLE", "h,u32,h,u32,i32->", ped, config, player, 0, 512)
        return true
    end,
    put_down = function(_player: string, ped: string)
        call("PED::DETACH_CARRIABLE_ENTITY", "h,b,b->", ped, true, true)
    end,
} :: Cuffs.Acts

local function speaking(ped: string): boolean
    local ok, yes = call("AUDIO::IS_ANY_SPEECH_PLAYING", "h->b", ped)
    return ok and yes == true
end

local function player_ped(): string?
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    return if ok and vise.native.handle_valid(ped) then ped else nil
end

Actions.voice = {
    quiet = function(ped: string): boolean
        local asked, mission, _why = pcall(vise.story.is_mission_active)
        local player = player_ped()
        return not (asked and mission == true) and not speaking(ped) and not (player ~= nil and speaking(player))
    end,
    say = function(line: string)
        pcall(vise.subtitle.show, line, LINE_MS)
    end,
    flinch = function(ped: string)
        local player = player_ped()
        if player then
            call("PED::_REQUEST_PED_FLINCH_AT_ENTITY", "h,i32,h,f32->", ped, 0, player, 1)
        end
    end,
    look = function(ped: string)
        local player = player_ped()
        if player then
            -- The database lists the second handle as the two u64 it is made of.
            call("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", ped, player, LINE_MS, false, 3, 0)
        end
    end,
} :: Reactions.Voice

return Actions
