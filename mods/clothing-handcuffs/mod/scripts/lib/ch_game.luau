--!strict
-- The game side of the prompts: who is nearby, how they are, and the controller.
-- Call only inside vise.on_tick.
local Flow = require("ch_flow")
local People = require("ch_people")

local Game = {}

-- The game's own controls for these buttons, read alongside the controller itself.
type Input = { pad: string, control: number }
local READ: { [string]: Input } = {
    up = { pad = "DPAD_UP", control = 0x0DC15ADD },
    down = { pad = "DPAD_DOWN", control = 0xB1DA5574 },
    left = { pad = "DPAD_LEFT", control = 0x1AF81D9E },
    right = { pad = "DPAD_RIGHT", control = 0x82A9B758 },
    back = { pad = "B", control = 0x22A3B800 },
    cuff = { pad = "X", control = 0xA4DB0458 },
    walk = { pad = "Y", control = 0x771D6E13 },
    accept = { pad = "A", control = 0x37933367 },
}
local AIM: Input = { pad = "LT", control = 0xF84FA74F }

-- What each button normally does on foot, paused while a prompt owns the button.
local MELEE = 0xB2F377E8
local PAUSED: { [string]: { number } } = {
    arrows = {
        0x4CF871D0, -- phone
        0x0F39B3D4, -- radar
        0x972F8D1E, -- character wheel
        0xE8342FF2, -- multiplayer info
        0x580C4473, -- HUD special
        0x22E0F7E7, 0x9785CE13, -- radio
    },
    back = {
        0xDB096B85, -- duck
        0x06052D11, -- dive
    },
    cuff = {
        MELEE,
        0xE30CD707, -- reload
    },
    walk = {
        0xCEFD9220, -- enter vehicle
        0xB73BCA77, 0xF19BE385, -- context
        0xF6BB7378, 0x424BD2D2, -- interact
    },
    carry = {
        0x07CE1E61, -- attack
        vise.joaat("INPUT_THROW"),
        MELEE,
        0xE30CD707, -- reload
        0xB73BCA77, 0xF19BE385, -- context
        0xF6BB7378, 0x424BD2D2, -- interact
    },
    -- With the locker's cursor on screen: everything above, and moving about.
    screen = {
        0xAC4BD4F1, -- weapon wheel
        0xD9D0E1C0, -- jump
        0x8FFC75D6, -- sprint
        0xF84FA74F, -- aim
        0xDE794E3E, -- cover
        0x7DCA9C75, -- talk
        0x9469BE68, -- draw weapon
        0xCEE12B50, -- special ability
        0x4D8FB4C1, 0xFDA83190, -- move
    },
}

-- The game keeps a short list of the people around someone. Its script call writes the list's
-- address: a count at byte 16, then a 16-byte handle for each person from byte 40.
local LIST_COUNT, LIST_FIRST = 16, 40
local LIST_MOST = 512 -- a higher count isn't a list
local LIST_READ = 128

-- That list may leave people out, so also ask for the closest person to the player and to a ring
-- of points around them. Neither way is known to include the dead every time.
local NEAR = 3
local RING = 8
local RING_RADIUS = 1.3
local SEARCH_RADIUS = 1.2

-- Farther out, a few points a call: fallen officers don't have to be found at once.
local FAR = 20
local FAR_POINTS = 24
local FAR_PER_CALL = 3
local FAR_RADIUS = 4
local far_at = 0

-- The parts of a person this build can't answer are logged once and read as "no".
local silent: { [string]: boolean } = {}

local function call(name: string, sig: string, ...: any): (boolean, any, any, any)
    return pcall(vise.native.call :: any, name, sig, ...)
end

local function pressed(input: Input): boolean
    if vise.input.pad_is_down(input.pad) then
        return true
    end
    local ok, down = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, input.control)
    return ok and down == true
end

function Game.player(): string?
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    return if ok and vise.native.handle_valid(ped) then ped else nil
end

local function in_vehicle(ped: string): boolean
    local ok, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    return not ok or inside == true
end

function Game.busy(player: string): boolean
    local ok, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", player)
    return not ok or dead == true or in_vehicle(player) or pressed(AIM)
end

local function position(ped: string): (number?, number, number)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not ok or type(x) ~= "number" then
        return nil, 0, 0
    end
    return x, y, z
end

local function closest(found: { string }, player: string, x: number, y: number, z: number, radius: number)
    local out = buffer.create(16)
    local called, any_found = call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
        x, y, z, radius, true, true, out, false, false, false, false)
    local ped = buffer.readstring(out, 0, 16)
    if called and any_found == true and vise.native.handle_valid(ped) and ped ~= player
        and table.find(found, ped) == nil then
        table.insert(found, ped)
    end
end

local function exists(ped: string): boolean
    local ok, yes = call("ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
    return ok and yes == true
end

-- The handles in the game's list at `address`. `read` answers nil for memory that isn't there.
function Game.listed(address: number, read: (address: number, size: number) -> buffer?): { string }
    local people: { string } = {}
    local head = if address ~= 0 then read(address, LIST_FIRST) else nil
    if head == nil then
        return people
    end
    local count = buffer.readu32(head, LIST_COUNT)
    if count == 0 or count > LIST_MOST or buffer.readu32(head, LIST_COUNT + 4) ~= 0 then
        return people
    end
    count = math.min(count, LIST_READ)
    local handles = read(address + LIST_FIRST, count * 16)
    if handles then
        for i = 0, count - 1 do
            table.insert(people, buffer.readstring(handles, i * 16, 16))
        end
    end
    return people
end

local function memory(address: number, size: number): buffer?
    local ok, bytes = pcall(vise.memory.read :: any, address, size)
    return if ok and type(bytes) == "buffer" then bytes else nil
end

local function list_near(player: string, x: number, y: number, z: number, reach: number): { string }
    local found: { string } = {}
    local out = buffer.create(64)
    if not call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", player, out, -1) then
        return found
    end
    local address = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 2 ^ 32
    for _, ped in Game.listed(address, memory) do
        if vise.native.handle_valid(ped) and ped ~= player and exists(ped) then
            local px, py, pz = position(ped)
            if px and (px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2 <= reach ^ 2 then
                table.insert(found, ped)
            end
        end
    end
    return found
end

function Game.nearby(player: string): { string }
    local x, y, z = position(player)
    if x == nil then
        return {}
    end
    local found = list_near(player, x, y, z, NEAR)
    for i = 0, RING do
        local turn = i * 2 * math.pi / RING
        local reach = if i == 0 then 0 else RING_RADIUS
        closest(found, player, x + reach * math.cos(turn), y + reach * math.sin(turn), z, SEARCH_RADIUS)
    end
    return found
end

-- Whoever is down within FAR metres. The rings 5, 10 and 15 metres out take about two seconds.
function Game.around(player: string): { string }
    local x, y, z = position(player)
    if x == nil then
        return {}
    end
    local found = list_near(player, x, y, z, FAR)
    for _ = 1, FAR_PER_CALL do
        local ring = far_at % 3 + 1
        local turn = far_at * 2 * math.pi / FAR_POINTS * 3
        closest(found, player, x + ring * 5 * math.cos(turn), y + ring * 5 * math.sin(turn), z, FAR_RADIUS)
        far_at = (far_at + 1) % FAR_POINTS
    end
    -- One cheap question each: asking everything about a whole crowd at once would cost frames.
    local down: { string } = {}
    for _, ped in found do
        local ok, health = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
        if ok and type(health) == "number" and health <= People.DOWN_HEALTH then
            table.insert(down, ped)
        end
    end
    return down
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

local function no_answer(name: string)
    if not silent[name] then
        silent[name] = true
        vise.log("Clothing: no answer from " .. name)
    end
end

local function is(name: string, ped: string): boolean
    local ok, yes = call(name, "h->b", ped)
    if not ok then
        no_answer(name)
    end
    return ok and yes == true
end

-- What kind of person the game counts someone as: 1 to 5 are the street's own, 7 a mission's cast
-- and 8 a scene's. The game calls everyone a "mission entity", so that can't tell them apart.
local function population(ped: string): number
    local ok, kind = call("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32", ped)
    if ok and type(kind) == "number" then
        return kind
    end
    no_answer("ENTITY::GET_ENTITY_POPULATION_TYPE")
    return -1
end

function Game.person(ped: string): People.Person?
    if not exists(ped) then
        return nil
    end
    local x, y, z = position(ped)
    local has_dead, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
    local has_health, health = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    local has_max, max_health = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h,b->i32", ped, false)
    local has_model, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    if x == nil or not (has_dead and has_health and has_max and has_model) then
        return nil
    end
    local faces, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    local moves, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
    speed = if moves and type(speed) == "number" then speed else 0
    local rising, ragdoll = is("TASK::IS_PED_GETTING_UP", ped), is("PED::IS_PED_RAGDOLL", ped)
    local fleeing = is("PED::IS_PED_FLEEING", ped)
    local active = rising or fleeing or (speed > 1.8 and not ragdoll)
    local down = ragdoll or rising or is("PED::_IS_PED_LYING_DOWN", ped)
    -- "Was knocked out" may stay true after they get up again, so it only counts on the ground.
    local cold = is("PED::IS_PED_INCAPACITATED", ped)
        or (down and not active and is("PED::WAS_PED_KNOCKED_OUT", ped))
    local player = Game.player()
    local fights, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, player or ped)
    local kind = population(ped)
    return {
        x = x, y = y, z = z,
        fx = if faces and type(fx) == "number" then fx else 0,
        fy = if faces and type(fy) == "number" then fy else 0,
        speed = speed,
        health = health,
        max_health = max_health,
        dead = dead == true,
        model = model_key(model),
        in_vehicle = in_vehicle(ped),
        cuffed = is("TASK::IS_PED_CUFFED", ped),
        out_cold = cold,
        up = not cold and not down,
        active = active,
        alarmed = fleeing or (fights and fighting == true) or is("PED::_IS_PED_ALERTED", ped),
        population = kind,
        mission = kind < 1 or kind > 5,
        carried = false, -- ch_mod knows whom the player carries
    }
end

function Game.carried(player: string): string?
    local ok, ped = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", player)
    return if ok and vise.native.handle_valid(ped) then ped else nil
end

function Game.buttons(): Flow.Buttons
    local down: Flow.Buttons = {}
    for name, input in READ do
        down[name] = pressed(input)
    end
    return down
end

function Game.pause(which: string)
    for _, control in PAUSED[which] do
        call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, false)
    end
end

-- Gives the whole controller to a screen.
function Game.pause_all()
    for which in PAUSED do
        Game.pause(which)
    end
end

function Game.punch()
    call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", 0, MELEE, 1)
end

return Game
