--!strict
-- The game side of the mod: people, the controller, places, clips and the camera.
-- Call only inside vise.on_tick. docs/close-quarters/build-notes.md lists which of these calls
-- still have to be seen working in the game.
local Camera = require("cq_camera")
local Nudge = require("cq_nudge")
local People = require("cq_people")
local Voice = require("cq_voice")

export type Near = { ped: string, away: number }
export type Object = { x: number, y: number, z: number, heading: number }
export type Car = { x: number, y: number, heading: number, boat: boolean, taken: boolean, speed: number }

local Game = {}

local NOBODY = string.rep("\0", 16)

-- The game's own controls for these buttons, read alongside the controller itself.
type Input = { pad: string, control: number? }
local READ: { [string]: Input } = {
    up = { pad = "DPAD_UP", control = 0x0DC15ADD },
    down = { pad = "DPAD_DOWN", control = 0xB1DA5574 },
    left = { pad = "DPAD_LEFT", control = 0x1AF81D9E },
    right = { pad = "DPAD_RIGHT", control = 0x82A9B758 },
    circle = { pad = "B", control = 0x22A3B800 },
    square = { pad = "X", control = 0xA4DB0458 },
    triangle = { pad = "Y", control = 0x771D6E13 },
    cross = { pad = "A", control = 0x37933367 },
    L1 = { pad = "LB" }, R1 = { pad = "RB" },
    L2 = { pad = "LT", control = 0xF84FA74F }, R2 = { pad = "RT" },
    L3 = { pad = "LS" }, R3 = { pad = "RS" },
}

-- What each button normally does on foot, paused while a prompt owns the button.
local PAUSED: { [string]: { number } } = {
    arrows = {
        0x4CF871D0, -- phone
        0x0F39B3D4, -- radar
        0x972F8D1E, -- character wheel
        0xE8342FF2, -- multiplayer info
        0x580C4473, -- HUD special
        0x22E0F7E7, 0x9785CE13, -- radio
    },
    triangle = {
        0xCEFD9220, -- enter vehicle
        0xB73BCA77, 0xF19BE385, -- context
        0xF6BB7378, 0x424BD2D2, -- interact
    },
    circle = {
        0xDB096B85, -- duck
        0x06052D11, -- dive
    },
    cross = {
        0xD9D0E1C0, -- jump
        0x8FFC75D6, -- sprint
    },
    -- The rest of the controller, for a scene or the free camera.
    rest = {
        0xB2F377E8, -- melee
        0xE30CD707, -- reload
        0xAC4BD4F1, -- weapon wheel
        0xF84FA74F, -- aim
        0x07CE1E61, -- attack
        0xDE794E3E, -- cover
        0x7DCA9C75, -- talk
        0x9469BE68, -- draw weapon
        0xCEE12B50, -- special ability
        0x4D8FB4C1, 0xFDA83190, -- move
        vise.joaat("INPUT_THROW"),
    },
}

-- The game's list of the people around someone: a count at byte 16, then a 16-byte handle each
-- from byte 40. The same way Clothing & Handcuffs reads it.
local LIST_COUNT, LIST_FIRST, LIST_MOST, LIST_READ = 16, 40, 512, 96

local silent: { [string]: boolean } = {}

local function call(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call :: any, name, sig, ...)
    if not ok and not silent[name] then
        silent[name] = true
        vise.log(string.sub("Close Quarters: no answer from " .. name, 1, 250))
    end
    return ok, a, b, c
end

local function is(name: string, ped: string): boolean
    local ok, yes = call(name, "h->b", ped)
    return ok and yes == true
end

local function number(name: string, sig: string, ...: any): number?
    local ok, value = call(name, sig, ...)
    return if ok and type(value) == "number" and value == value then value else nil
end

local function handle(name: string, sig: string, ...: any): string?
    local ok, value = call(name, sig, ...)
    return if ok and vise.native.handle_valid(value) then value else nil
end

local function point(name: string, sig: string, ...: any): (number?, number, number)
    local ok, x, y, z = call(name, sig, ...)
    if not ok or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
        return nil, 0, 0
    end
    return x, y, z
end

-- People --------------------------------------------------------------------------------------

function Game.player(): string?
    return handle("PLAYER::PLAYER_PED_ID", "->h")
end

function Game.partner(): string?
    return handle("PLAYER::_GET_PARTNER_PED", "->h")
end

local function exists(ped: string): boolean
    return is("ENTITY::DOES_ENTITY_EXIST", ped)
end

local function position(ped: string): (number?, number, number)
    return point("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
end

local function in_vehicle(ped: string): boolean
    local ok, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    return not ok or inside == true
end

-- GET_ENTITY_MODEL's 64-bit key as 16 hex digits, or "" when it isn't one: nobody's model.
local function model_key(model: any): string
    if type(model) == "string" then
        local digits = string.match(model, "^0[xX](%x+)$")
        if digits and #digits <= 16 then
            return string.rep("0", 16 - #digits) .. string.upper(digits)
        end
    end
    return ""
end

local function memory(address: number, size: number): buffer?
    local ok, bytes = pcall(vise.memory.read :: any, address, size)
    return if ok and type(bytes) == "buffer" then bytes else nil
end

local function listed(player: string): { string }
    local people: { string } = {}
    local out = buffer.create(64)
    if not call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", player, out, -1) then
        return people
    end
    local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 2 ^ 32
    local head = if address ~= 0 then memory(address, LIST_FIRST) else nil
    if head == nil then
        return people
    end
    local count = buffer.readu32(head, LIST_COUNT)
    if count == 0 or count > LIST_MOST or buffer.readu32(head, LIST_COUNT + 4) ~= 0 then
        return people
    end
    count = math.min(count, LIST_READ)
    local handles = memory(address + LIST_FIRST, count * 16)
    if handles then
        for i = 0, count - 1 do
            table.insert(people, buffer.readstring(handles, i * 16, 16))
        end
    end
    return people
end

local function closest(x: number, y: number, z: number, radius: number): string?
    local out = buffer.create(16)
    local ok, found = call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
        x, y, z, radius, true, true, out, false, false, false, false)
    local ped = buffer.readstring(out, 0, 16)
    return if ok and found == true and vise.native.handle_valid(ped) then ped else nil
end

-- Everyone within `reach`, nearest first.
function Game.nearby(player: string, reach: number): { Near }
    local x, y, z = position(player)
    local found: { Near } = {}
    if x == nil then
        return found
    end
    local seen: { [string]: boolean } = { [player] = true }
    local function add(ped: string?)
        if ped == nil or seen[ped] or not vise.native.handle_valid(ped) or not exists(ped) then
            return
        end
        seen[ped] = true
        local px, py, pz = position(ped)
        if px then
            local away = math.sqrt((px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2)
            if away <= reach then
                table.insert(found, { ped = ped, away = away })
            end
        end
    end
    for _, ped in listed(player) do
        add(ped)
    end
    local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", player)
    if ok and type(fx) == "number" and type(fy) == "number" then
        for _, ahead in { 1.2, 2.8, 4.6 } do
            add(closest(x + fx * ahead, y + fy * ahead, z, 1.2))
        end
    end
    table.sort(found, function(a, b)
        return a.away < b.away
    end)
    return found
end

function Game.person(ped: string): People.Person?
    if not exists(ped) then
        return nil
    end
    local x, y, z = position(ped)
    local has_dead, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
    local health = number("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    local max_health = number("ENTITY::GET_ENTITY_MAX_HEALTH", "h,b->i32", ped, false)
    local has_model, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    if x == nil or not has_dead or health == nil or max_health == nil or not has_model then
        return nil
    end
    local fx, fy = point("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    local speed = number("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) or 0
    local ragdoll, rising = is("PED::IS_PED_RAGDOLL", ped), is("TASK::IS_PED_GETTING_UP", ped)
    local down = ragdoll or rising or is("PED::_IS_PED_LYING_DOWN", ped)
    local player = Game.player()
    local fights, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, player or ped)
    return {
        x = x, y = y, z = z,
        fx = fx or 0, fy = if fx then fy else 0,
        speed = speed,
        health = health,
        max_health = max_health,
        dead = dead == true,
        model = model_key(model),
        male = is("PED::IS_PED_MALE", ped),
        in_vehicle = in_vehicle(ped),
        cuffed = is("TASK::IS_PED_CUFFED", ped),
        -- "Was knocked out" may stay true after they get up again, so it only counts on the ground.
        cold = is("PED::IS_PED_INCAPACITATED", ped) or (down and is("PED::WAS_PED_KNOCKED_OUT", ped)),
        ragdoll = ragdoll,
        down = down,
        alarmed = is("PED::IS_PED_FLEEING", ped) or (fights and fighting == true) or is("PED::_IS_PED_ALERTED", ped),
        population = number("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32", ped) or -1,
        carried = false,
    }
end

-- Where a bone is, or a point at that height when the game doesn't say.
local function bone(ped: string, name: string, up: number): (number?, number, number)
    local hash = vise.joaat(name)
    local index = number("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", ped, if hash >= 2 ^ 31 then hash - 2 ^ 32 else hash)
    if index and index >= 0 then
        local x, y, z = point("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, index)
        if x and (x ~= 0 or y ~= 0) then
            return x, y, z
        end
    end
    local x, y, z = position(ped)
    return x, y, z + up
end

function Game.head(ped: string): Camera.Point?
    local x, y, z = bone(ped, "skel_head", 0.65)
    return if x then { x = x, y = y, z = z } else nil
end

-- How far apart the closest pair of a left and a right hand is.
function Game.hands_apart(a: string, b: string): number
    local best = math.huge
    for _, pair in { { "skel_l_hand", "skel_r_hand" }, { "skel_r_hand", "skel_l_hand" } } do
        local ax, ay, az = bone(a, pair[1], 0)
        local bx, by, bz = bone(b, pair[2], 0)
        if ax and bx then
            best = math.min(best, math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2))
        end
    end
    return best
end

function Game.sees(a: string, b: string): boolean
    local ok, clear = call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", a, b, true, false)
    return not ok or clear == true
end

-- Whether the game's own L2 focus is on this person.
function Game.focused(ped: string): boolean
    local ok, yes = call("PLAYER::IS_PLAYER_TARGETTING_ENTITY", "i32,h,b->b", 0, ped, false)
    return ok and yes == true
end

-- What stops the mod: a weapon in hand, running, driving, dying, water too deep, a mission.
function Game.armed(player: string): boolean
    local ok, armed = call("WEAPON::IS_PED_ARMED", "h,i32->b", player, 7)
    return ok and armed == true
end

function Game.sprinting(player: string): boolean
    return is("TASK::IS_PED_SPRINTING", player)
end

function Game.wanted(player: string): boolean
    local level = number("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player)
    return level ~= nil and level > 0
end

-- A mission, a cutscene or a black screen: the game is telling its own story now.
function Game.story(): boolean
    local asked, mission = pcall(vise.story.is_mission_active :: any)
    if asked and mission == true then
        return true
    end
    local ok, cutscene = call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b")
    local faded, black = call("CAMERA::IS_SCREEN_FADED_OUT", "->b")
    return (ok and cutscene == true) or (faded and black == true)
end

-- Places --------------------------------------------------------------------------------------

function Game.interior(ped: string): number
    local id = number("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    if id == nil or id == 0 then
        return 0
    end
    local ok, valid = call("INTERIOR::IS_VALID_INTERIOR", "i32->b", id)
    return if ok and valid == true then id else 0
end

local function heading(entity: string): number
    return math.deg(number("ENTITY::GET_ENTITY_HEADING", "h->f32", entity) or 0) -- radians in this game
end

function Game.object(x: number, y: number, z: number, radius: number, key: string): Object?
    for _, mission in { true, false } do
        local object = handle("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, z, radius, "0x" .. key, 0, mission)
        if object and exists(object) then
            local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", object)
            local ox, oy, oz = position(object)
            if ok and model_key(model) == key and ox then
                return { x = ox, y = oy, z = oz, heading = heading(object) }
            end
        end
    end
    return nil
end

function Game.vehicle(x: number, y: number, z: number, radius: number): Car?
    local car = handle("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, radius, 0, 70)
    local cx, cy = nil, 0
    if car and exists(car) then
        cx, cy = position(car)
    end
    if car == nil or cx == nil then
        return nil
    end
    local free, driver = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, -1)
    return {
        x = cx, y = cy, heading = heading(car), boat = false,
        taken = not free or driver ~= true,
        speed = number("ENTITY::GET_ENTITY_SPEED", "h->f32", car) or 0,
    }
end

-- Whether nothing solid is between this person and a point.
function Game.clear(ped: string, x: number, y: number, z: number): boolean
    local ok, clear = call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_COORD", "h,v3,b,b->b", ped, x, y, z, true, false)
    return not ok or clear == true
end

-- 0 on land to 1 under water.
function Game.water(ped: string): number
    if not is("ENTITY::IS_ENTITY_IN_WATER", ped) then
        return 0
    end
    return number("ENTITY::GET_ENTITY_SUBMERGED_LEVEL", "h->f32", ped) or 0
end

-- Moving people -------------------------------------------------------------------------------

function Game.walk(ped: string, x: number, y: number, z: number)
    call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, x, y, z, 1, NOBODY, false, 0, -1)
end

function Game.look(ped: string, at: string, ms: number)
    call("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", ped, at, ms, false, 3, 0)
end

function Game.face(ped: string, at: string, ms: number)
    local x, y, z = position(at)
    if x then
        call("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", ped, x, y, z, ms)
    end
end

function Game.stand(ped: string, ms: number)
    call("TASK::TASK_STAND_STILL", "h,i32->", ped, ms)
end

function Game.put(ped: string, x: number, y: number, z: number, degrees: number)
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0)
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.rad(degrees))
end

-- Stands someone in front of `at`, `ahead` and to the `side`, turned by `degrees`. Only over a
-- step: nobody jumps across the street.
function Game.beside(ped: string, at: string, ahead: number, side: number, degrees: number): boolean
    local x, y, z = position(at)
    local px, py = position(ped)
    if x == nil or px == nil or (px - x) ^ 2 + (py - y) ^ 2 > 2 ^ 2 then
        return false
    end
    local facing = heading(at)
    local nx, ny = Nudge.from(x, y, facing, ahead, side)
    Game.put(ped, nx, ny, z, facing + degrees)
    return true
end

function Game.turn(ped: string, by: number)
    local now = number("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    if now then
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, now + math.rad(by))
    end
end

function Game.collide(a: string, b: string, on: boolean)
    for _, pair in { { a, b }, { b, a } } do
        call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", pair[1], pair[2], on)
    end
end

-- Strangers ignore the street while they are with the player.
function Game.calm(ped: string, on: boolean)
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, on)
end

function Game.flinch(ped: string, from: string)
    call("PED::_REQUEST_PED_FLINCH_AT_ENTITY", "h,i32,h,f32->", ped, 0, from, 1)
end

function Game.fight(ped: string, who: string)
    call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", ped, who, 0, 16, 0, 0)
end

function Game.flee(ped: string, who: string)
    call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", ped, who, 4, 0)
end

function Game.wander(ped: string)
    call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
    call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", ped, 10, 10)
end

function Game.follow(ped: string, player: string, run: boolean)
    call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->",
        ped, player, 0.7, -0.6, 0, if run then 2 else 1, -1, 0.8, true, false, false, false, false)
end

local PARTNER_WALK = 745 -- lets someone be the game's walking partner
local MOOD = 0x81038CCA
-- The way ViceNET (MIT) makes a stranger take the player's hand.
function Game.hold_hands(ped: string, player: string)
    call("PED::_PUSH_TEMPORARY_MOOD_ON_PED", "h,u32->", ped, MOOD)
    call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, PARTNER_WALK, true)
    call("PED::_SET_PED_KEEP_PARTNER_MOTION", "h,b->", ped, true)
    call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", player, 836, false)
    call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", player, 927, true)
    Game.calm(ped, true)
    Game.walk_together(ped, player)
end

function Game.walk_together(ped: string, player: string)
    call("TASK::TASK_FOLLOW_AND_CONVERSE_WITH_PED", "h,h,b,b,f32,f32,u64,f32,f32,f32,f32,i32,h->",
        ped, player, false, false, -1, 0.25, 0x680, 0, 0, 1.5, 2, 4, NOBODY)
    call("PED::SET_PED_KEEP_TASK", "h,b->", ped, true)
end

function Game.let_go(ped: string, player: string)
    call("PED::_REMOVE_TEMPORARY_MOOD_FROM_PED", "h,u32->", ped, MOOD)
    call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, PARTNER_WALK, false)
    call("PED::_SET_PED_KEEP_PARTNER_MOTION", "h,b->", ped, false)
    call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", player, 927, false)
    call("PED::SET_PED_KEEP_TASK", "h,b->", ped, false)
end

-- Voices --------------------------------------------------------------------------------------

-- Has someone say one of the game's recorded lines to `to`. False when their voice doesn't have
-- it or they are already talking.
function Game.speak(ped: string, line: number, to: string): boolean
    local ok, said = call("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,sbuf->b", ped, Voice.request(line, to))
    return ok and said == true
end

function Game.speaking(ped: string): boolean
    return is("AUDIO::IS_ANY_SPEECH_PLAYING", ped)
end

-- Whether the story has people talking.
function Game.conversation(): boolean
    local ok, yes = call("AUDIO::_IS_ANY_SCRIPTED_CONVERSATION_ONGOING", "b->b", false)
    return ok and yes == true
end

-- Clips ---------------------------------------------------------------------------------------

local AT_POINT = 0x1000 -- both people's clips share one origin
local ON_FURNITURE = 0x200 + 0x800 -- no collision or gravity while lying on something

type Name = string | number
local function named(name: Name): Name
    return if type(name) == "string" and string.sub(name, 1, 2) == "0x" then tonumber(name) or name else name
end

function Game.load(dict: Name): boolean
    dict = named(dict)
    local ok, loaded = pcall(vise.anim.has_dict_loaded :: any, dict)
    if ok and loaded == true then
        return true
    end
    pcall(vise.anim.request_dict :: any, dict)
    return false
end

-- `how.at` is the point both clips are measured from: x, y, z on the floor and degrees.
function Game.play(ped: string, dict: Name, clip: Name, how: any): boolean
    local options: any = {
        rate = how.rate or 1, start_phase = how.phase or 0, loop = how.loop == true,
        hold_last_frame = not how.loop and not how.upper, upper_body = how.upper, secondary = how.upper,
        movable = how.upper, blend_in = how.blend or 0.25, blend_out = how.blend or 0.25, auto_request = true,
    }
    if how.at then
        options.flags = AT_POINT + ON_FURNITURE
        options.pos = { x = how.at.x, y = how.at.y, z = how.at.z }
        options.rot = { x = 0, y = 0, z = how.at.heading }
    end
    local ok, result = pcall(vise.anim.play :: any, ped, named(dict), named(clip), options)
    return ok and type(result) == "table" and result.status ~= "unavailable"
end

function Game.playing(ped: string, dict: Name, clip: Name): boolean
    local ok, yes = pcall(vise.anim.is_playing :: any, ped, named(dict), named(clip))
    return ok and yes == true
end

function Game.stop(ped: string, blend: number)
    pcall(vise.anim.stop :: any, ped, nil, nil, blend)
    call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
end

-- Ends one clip and leaves whatever the game had the person doing.
function Game.stop_clip(ped: string, dict: Name, clip: Name, blend: number)
    pcall(vise.anim.stop :: any, ped, named(dict), named(clip), blend)
end

-- The controller ------------------------------------------------------------------------------

function Game.buttons(): { [string]: boolean }
    local down: { [string]: boolean } = {}
    for name, input in READ do
        down[name] = vise.input.pad_is_down(input.pad)
        if not down[name] and input.control then
            local ok, yes = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, input.control)
            down[name] = ok and yes == true
        end
    end
    return down
end

local DEAD = 0.18
local function axis(name: string): number
    local ok, value = pcall(vise.input.pad_axis :: any, name)
    if not ok or type(value) ~= "number" or math.abs(value) < DEAD then
        return 0
    end
    return math.sign(value) * (math.abs(value) - DEAD) / (1 - DEAD)
end

function Game.sticks(): { lx: number, ly: number, rx: number, ry: number }
    return { lx = axis("LX"), ly = axis("LY"), rx = axis("RX"), ry = axis("RY") }
end

-- The game ignores these buttons this tick.
function Game.pause(which: string)
    for _, control in PAUSED[which] do
        call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, false)
    end
end

function Game.pause_all()
    for which in PAUSED do
        Game.pause(which)
    end
end

-- The camera ----------------------------------------------------------------------------------

local CAMERA = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ORDER = 2
local cam: number? = nil

-- What the player sees now, whoever drives the camera.
function Game.view(): Camera.Pose?
    local x, y, z = point("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local pitch, roll, yaw = point("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", ORDER)
    if x == nil or pitch == nil or (x == 0 and y == 0 and z == 0) then
        x, y, z = point("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
        pitch, roll, yaw = point("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ORDER)
    end
    if x == nil or pitch == nil then
        return nil
    end
    local fov = number("CAMERA::GET_FINAL_RENDERED_CAM_FOV", "->f32") or 0
    return {
        x = x, y = y, z = z, pitch = math.deg(pitch), roll = math.deg(roll), yaw = math.deg(yaw),
        fov = if fov >= 10 and fov <= 120 then fov else 50,
    }
end

-- False while the game itself uses a fixed camera, as in a tattoo chair or at a mirror.
function Game.own_camera(): boolean
    local ok, gameplay = call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b")
    return ok and gameplay == false and cam == nil
end

function Game.camera_on(pose: Camera.Pose, ms: number): boolean
    if cam then
        return true
    end
    local made = number("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", CAMERA, pose.x, pose.y, pose.z,
        math.rad(pose.pitch), math.rad(pose.roll), math.rad(pose.yaw), pose.fov, true, ORDER)
    if made == nil or made == 0 then
        return false
    end
    cam = made
    call("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, true)
    call("CAMERA::SET_CAM_NEAR_CLIP", "i32,f32->", made, 0.05)
    call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, ms, true, false, 0)
    return true
end

function Game.camera_set(pose: Camera.Pose)
    if cam then
        call("CAMERA::SET_CAM_COORD", "i32,v3,b->", cam, pose.x, pose.y, pose.z, false)
        call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam, math.rad(pose.pitch), math.rad(pose.roll), math.rad(pose.yaw), ORDER, false)
        call("CAMERA::SET_CAM_FOV", "i32,f32->", cam, pose.fov)
    end
end

-- Loads the world around the free camera instead of around the player.
function Game.camera_focus(pose: Camera.Pose?)
    if pose then
        call("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", pose.x, pose.y, pose.z, 0, 0, 0)
    else
        call("STREAMING::CLEAR_FOCUS", "->")
    end
end

function Game.camera_off(ms: number)
    local mine = cam
    if mine == nil then
        return
    end
    cam = nil
    call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, ms, true, false, 0)
    local ok, there = call("CAMERA::DOES_CAM_EXIST", "i32->b", mine)
    if ok and there == true then
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", mine, false)
        call("CAMERA::DESTROY_CAM", "i32,b->", mine, false)
    end
    Game.camera_focus(nil)
end

function Game.freeze(ped: string, on: boolean)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, on)
end

return Game
