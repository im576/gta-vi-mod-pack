-- Whole outfits changed for another mod (Close Quarters asks over VISE's event bus).
local T = require("vise_test")
local Look = require("ch_look")

local JACKET, UNDIES, HAT, BODY_TOP, BODY_BOTTOM = "B82D0DBA", "768BC00A", "9925C067", "34596CE1", "4E347DC1"
local function model(name: string): string
    return string.sub(vise.mm3_64(name), 3)
end
local ADULT, CHILD, JASON = model("a_m_y_kl_genpop_casual_mixed_mid_00"), model("cs_tomas_kid"), "C2EF4E3028B7EF11"
local PED = string.rep("\7", 16)
local HEX = string.rep("07", 16)

local function piece(item: string, category: string)
    return { item = item, category = category, key = "-" }
end

local replies: { [string]: any } = {}
vise.events.on("clothing_handcuffs:reply", function(payload)
    replies[payload.id] = payload
end)

local function world(over: any)
    local person: any = {
        x = 0, y = 0, z = 0, fx = 0, fy = 1, speed = 0, health = 200, max_health = 200, dead = false, model = ADULT,
        in_vehicle = false, cuffed = false, out_cold = false, up = true, active = false, alarmed = false, mission = false,
        population = 4, carried = false,
    }
    for key, value in over or {} do
        person[key] = value
    end
    local w: any = { person = person, changes = 0, bodies = 0, worn = {
        piece("00000011", BODY_TOP), piece("00000012", BODY_BOTTOM),
        piece("00000001", JACKET), piece("00000004", UNDIES), piece("00000007", HAT),
    } }
    w.look = Look.new({
        worn = function(_, reply)
            reply(table.clone(w.worn), nil)
        end,
        change = function(_, off, on, reply)
            w.changes += 1
            if w.broken then
                reply(false, "broken")
                return
            end
            for _, gone in off do
                for i = #w.worn, 1, -1 do
                    if w.worn[i].item == gone.item then
                        table.remove(w.worn, i)
                    end
                end
            end
            for _, new in on do
                table.insert(w.worn, new)
            end
            reply(true)
        end,
        add_body = function(_, reply)
            w.bodies += 1
            table.insert(w.worn, piece("00000011", BODY_TOP))
            table.insert(w.worn, piece("00000012", BODY_BOTTOM))
            reply(true)
        end,
    }, function()
        return w.person
    end)
    return w
end

local count = 0
local function ask(w: any, look: any, ped: any?): any
    count += 1
    local id = "test" .. count
    vise.events.emit("clothing_handcuffs:look", { id = id, ped = ped or HEX, look = look })
    Look.tick(w.look)
    return replies[id]
end

local function wears(w: any): string
    local items = {}
    for _, worn in w.worn do
        table.insert(items, string.sub(worn.item, -2))
    end
    table.sort(items)
    return table.concat(items, " ")
end

T.test("underwear, nothing and back: everything that came off goes on again", function()
    for _, who in { ADULT, JASON } do
        local w = world({ model = who })
        T.equal(ask(w, "partial").ok, true)
        T.equal(wears(w), "04 07 11 12", "the underwear and the hat stay")
        T.equal(ask(w, "nude").ok, true)
        T.equal(wears(w), "07 11 12")
        T.equal(ask(w, "clothed").ok, true)
        T.equal(wears(w), "01 04 07 11 12")
        T.equal(ask(w, "clothed").ok, true, "nothing left to do")
        T.equal(w.changes, 3)
    end
end)

T.test("children, unknown models, and anyone cuffed, carried, knocked out or dead are refused", function()
    for _, over in { { model = CHILD }, { model = "" }, { cuffed = true }, { carried = true }, { out_cold = true }, { dead = true }, { health = 8 } } :: { any } do
        for _, want in { "partial", "nude" } do
            local w = world(over)
            T.equal(ask(w, want).ok, false)
            T.equal(w.changes + w.bodies, 0)
        end
    end
    T.equal(ask(world({ model = CHILD }), "clothed").ok, false)
end)

T.test("a model without a body gets one first, and a failed change forgets nothing", function()
    local w = world()
    table.remove(w.worn, 1)
    T.equal(ask(w, "partial").ok, true)
    T.equal(w.bodies, 1)
    w.broken = true
    T.equal(ask(w, "clothed").ok, false)
    w.broken = false
    T.equal(ask(w, "clothed").ok, true)
    T.truthy(string.find(wears(w), "01"), "the jacket is back")
end)

T.test("a request that makes no sense is ignored", function()
    local w = world()
    for _, bad in { "07", string.rep("zz", 16), 7 } :: { any } do
        T.equal(ask(w, "nude", bad), nil)
    end
    T.equal(ask(w, "naked"), nil)
    T.equal(w.changes, 0)
end)
