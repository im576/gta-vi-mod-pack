-- What the mod asks the game about people, with fake natives, and the lines it logs for testing.
local T = require("vise_test")
local Game = require("ch_game")
local Garments = require("ch_garments")
local Report = require("ch_report")

local ADULT = 0x005EECF9D1881384
local PLAYER, PED = 1, 7

local function handle(id: number): string
    return string.char(id) .. string.rep("\0", 15)
end

-- The game's list of nearby people as it lies in memory: a count at byte 16, handles from byte 40.
local function memory(count: number, ids: { number })
    local whole = buffer.create(40 + 16 * math.max(#ids, 1))
    buffer.writeu32(whole, 16, count)
    for i, id in ids do
        buffer.writestring(whole, 40 + (i - 1) * 16, handle(id))
    end
    return function(address: number, size: number): buffer?
        local from = address - 0x7000
        if from < 0 or from + size > buffer.len(whole) then
            return nil
        end
        local part = buffer.create(size)
        buffer.copy(part, 0, whole, from, size)
        return part
    end
end

T.test("reads everyone in the game's list of nearby people, and nothing that isn't one", function()
    local people = Game.listed(0x7000, memory(2, { 7, 9 }))
    T.equal(#people, 2)
    T.equal(people[1], handle(7))
    T.equal(people[2], handle(9))
    T.equal(#Game.listed(0, memory(2, { 7, 9 })), 0, "no list")
    T.equal(#Game.listed(0x100, memory(2, { 7, 9 })), 0, "unreadable")
    T.equal(#Game.listed(0x7000, memory(0, {})), 0, "empty")
    local many = table.create(200, 7)
    T.equal(#Game.listed(0x7000, memory(200, many)), 128, "no more than one read holds")
    T.equal(#Game.listed(0x7000, memory(70000, many)), 0, "not a list")
    T.equal(#Game.listed(0x7000, memory(5, { 7, 9 })), 0, "cut short")
end)

local function fake_person(health: number)
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", PLAYER)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", { 10, 20, 30 })
    T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", health)
    T.fake("ENTITY::GET_ENTITY_MAX_HEALTH", "i32", 200)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", ADULT)
    T.fake("PED::GET_CLOSEST_PED", "b", true)
    T.fake_out_buf("PED::GET_CLOSEST_PED", 6, "u64", PED)
end

T.test("MOD-004 only the street's own people can be cuffed, not a mission's or a scene's", function()
    fake_person(200)
    local before = Game.person(handle(PED)) :: any
    T.equal(before.mission, true, "no answer counts as a mission")
    for kind, mission in { [0] = true, [1] = false, [3] = false, [5] = false, [6] = true, [7] = true, [8] = true } do
        T.fake("ENTITY::GET_ENTITY_POPULATION_TYPE", "u32", kind)
        T.equal((Game.person(handle(PED)) :: any).mission, mission, "kind " .. kind)
    end
end)

T.test("MOD-011 the wide look only returns people who are down", function()
    fake_person(200)
    T.equal(#Game.nearby(handle(PLAYER)), 1)
    T.equal(#Game.around(handle(PLAYER)), 0)
    fake_person(8)
    T.equal(#Game.around(handle(PLAYER)), 1)
end)

T.test("the testing lines say why a prompt is missing and fit in the log", function()
    fake_person(200)
    T.fake("ENTITY::GET_ENTITY_POPULATION_TYPE", "u32", 7)
    local person = Game.person(handle(PED)) :: any
    local line = Report.person(person, person)
    for _, part in { "adult", "health 200/200", "kind 7", "mission", "clothes no", "cuff no" } do
        T.truthy(string.find(line, part, 1, true), part .. " in: " .. line)
    end
    for _, flag in { "dead", "out_cold", "up", "active", "alarmed", "cuffed", "in_vehicle" } do
        person[flag] = true
    end
    T.truthy(#Report.person(person, person) < 230)
    line = Report.player({ { item = "00000011", category = "34596CE1", key = "-" } } :: { Garments.Piece }, nil, true, 2, false, false)
    T.equal(line, "you: 1 pieces, body no; handcuffs added, 2 carried, slot false, hand false")
end)
