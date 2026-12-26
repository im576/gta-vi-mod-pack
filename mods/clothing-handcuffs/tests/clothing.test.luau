-- The whole mod in a made-up world: taking clothes, handcuffs, carrying, and what is saved.
local T = require("vise_test")
local Cuffs = require("ch_cuffs")
local Flow = require("ch_flow")
local Garments = require("ch_garments")
local Locker = require("ch_locker")
local Mod = require("ch_mod")

local function falsy(value: any, message: string?)
    T.equal(value, false, message)
end

local JACKET, SHIRT, PANTS, UNDIES, SHOES, SOCKS, HAT =
    "B82D0DBA", "1B3E549C", "1D4C528A", "768BC00A", "D7C6BADD", "7B420F92", "9925C067"
local BODY_TOP, BODY_BOTTOM = "34596CE1", "4E347DC1"

Mod.SETTLE_SECONDS = 1 -- each test starts a new world; script.test.luau waits the real time

local function model(name: string): string
    return string.sub(vise.mm3_64(name), 3)
end
local ADULT = model("a_m_y_kl_genpop_casual_mixed_mid_00")
local POLICE = model("s_m_x_kl_policedispatch_00")
local CHILD = model("cs_tomas_kid")

local function piece(item: string, category: string)
    return { item = item, category = category, key = "-" }
end

local function outfit()
    return {
        piece("00000011", BODY_TOP), piece("00000012", BODY_BOTTOM),
        piece("00000001", JACKET), piece("00000002", SHIRT), piece("00000003", PANTS),
        piece("00000004", UNDIES), piece("00000005", SHOES), piece("00000006", SOCKS),
    }
end

-- Dead on the ground a metre from the player, facing away.
local function person(over: any): any
    local p = {
        x = 1, y = 0, z = 0, fx = 1, fy = 0, speed = 0, health = 0, max_health = 200, dead = true,
        model = ADULT, in_vehicle = false, cuffed = false, out_cold = false, up = false,
        active = false, alarmed = false, mission = false, carried = false,
    }
    for k, v in over or {} do
        (p :: any)[k] = v
    end
    return p
end

local function standing(over: any): any
    local p = person({ dead = false, health = 200, up = true })
    for k, v in over or {} do
        p[k] = v
    end
    return p
end

local function cuffed(): any
    return standing({ cuffed = true })
end

-- The player at the origin and whoever is in `people`. Clothes and handcuffs do as asked
-- unless a flag says the game refuses.
local function world(ana: any, without_locker: boolean?)
    local w: any = {
        people = { me = standing({ x = 0 }), ana = ana or person() },
        clothes = { ana = outfit() },
        down = {}, busy = false, paused = {}, removes = 0, keep_on = {},
        generation = 1, saved = {}, save_fails = false, saves = 0,
        slot = false, hand = false, gives = 0, takes = 0, punches = 0, stands = 0, order = "", said = {}, changes = 0,
        chance = 0, start = false,
    }
    local function others()
        local list = {}
        for id in w.people do
            if id ~= "me" then
                table.insert(list, id)
            end
        end
        return list
    end
    local function take_off(ped: string, item: string)
        for i, p in w.clothes[ped] or {} do
            if p.item == item and not w.keep_on[item] then
                table.remove(w.clothes[ped], i)
                break
            end
        end
    end
    local parts = {
        game = {
            player = function() return w.player or "me" end,
            busy = function() return w.busy end,
            nearby = others,
            around = others,
            person = function(ped) return w.people[ped] end,
            carried = function() return w.carried end,
            buttons = function() return w.down end,
            pause = function(which) w.paused[which] = (w.paused[which] or 0) + 1 end,
            punch = function() w.punches += 1 end,
        },
        clothes = {
            worn = function(ped, reply)
                if w.clothes[ped] then reply(table.clone(w.clothes[ped]), nil) else reply(nil, "gone") end
            end,
            remove = function(ped, garments, reply)
                w.removes += 1
                for _, garment in garments do
                    take_off(ped, garment.item)
                end
                reply(true, nil)
            end,
            change = function(ped, off, on, reply)
                w.changes += 1
                for _, p in off do
                    take_off(ped, p.item)
                end
                for _, p in on do
                    table.insert(w.clothes[ped], piece(p.item, p.category))
                end
                reply(true, nil)
            end,
            add_body = function(ped, reply)
                table.insert(w.clothes[ped], piece("00000011", BODY_TOP))
                table.insert(w.clothes[ped], piece("00000012", BODY_BOTTOM))
                reply(true, nil)
            end,
            cancel = function() end,
        },
        backend = {
            get = function(name) return w.generation, w.saved[name], nil end,
            set = function(name, generation, payload)
                if w.save_fails or generation ~= w.generation then
                    return false, "refused"
                end
                w.saves += 1
                w.saved[name] = payload
                return true, nil
            end,
        },
        acts = {
            ready = function() return true end,
            has = function() return w.slot end,
            in_hand = function() return w.slot and w.hand end,
            give = function() w.slot = not w.slot_stuck; w.gives += 1 end,
            take = function() w.slot = w.slot_stuck == true; w.takes += 1 end,
            cuff = function(ped) w.people[ped].cuffed = not w.cuff_refused end,
            uncuff = function(ped) w.people[ped].cuffed = false end,
            follow = function(_, _, run) w.order = if run then "run" else "walk" end,
            stand = function() w.order = "stand"; w.stands += 1 end,
            release = function() w.order = "go" end,
            sees = function() return not w.wall end,
            lift = function(_, ped) w.carried = ped; return true end,
            put_down = function() w.carried = nil end,
        },
        voice = {
            quiet = function() return true end,
            say = function(line) table.insert(w.said, line) end,
            flinch = function() end,
            look = function() end,
        },
        settings = { drop_chance = function() return w.chance end, start_with_cuffs = function() return w.start end },
        keep_clothes = not without_locker,
        log = function(text) w.log = text end,
    }
    w.mod = Mod.new(parts :: any)
    function w.run(seconds: number)
        for i = 1, math.ceil(seconds / 0.05) do
            Mod.tick(w.mod, 0.05)
            if i % 5 == 0 then
                vise.wait(0)
            end
        end
    end
    function w.press(button: string, seconds: number)
        w.down = { [button] = true }
        w.run(seconds)
        w.down = {}
        w.run(0.05)
    end
    function w.tap(button: string)
        w.press(button, 0.1)
    end
    function w.hold(button: string)
        w.press(button, 1.2)
    end
    function w.labels()
        local view = Mod.view(w.mod)
        local out = {}
        for _, row in if view then view.rows else {} do
            table.insert(out, (if row.ring then "hold " else "") .. row.button .. " " .. row.label)
        end
        return table.concat(out, ", ")
    end
    function w.locker()
        local rows = Locker.read(w.mod.locker) or {}
        local out = {}
        for _, row in rows do
            table.insert(out, row.item .. "x" .. row.count)
        end
        return table.concat(out, " ")
    end
    function w.load(saved: any)
        w.generation += 1
        w.saved = saved
        w.run(Mod.SETTLE_SECONDS + 1.5)
    end
    -- True while the mod keeps these buttons from the game.
    function w.pauses(which: string): boolean
        local before = w.paused[which] or 0
        w.run(0.2)
        return (w.paused[which] or 0) > before
    end
    w.run(Mod.SETTLE_SECONDS + 0.8)
    return w
end

-- A world where the player already has handcuffs in hand.
local function with_cuffs(ana: any)
    local w = world(ana)
    w.slot, w.hand = true, true
    w.run(0.6)
    return w
end

local CLOSED = "right CLOTHING, hold back STRIP ALL"
local ALL = "up JACKET, right PANTS, down UNDERWEAR, left SHOES, hold back STRIP ALL, back BACK"
local NO_JACKET = "up SHIRT, right PANTS, down UNDERWEAR, left SHOES, hold back STRIP ALL, back BACK"
local EVERYTHING = "00000001x1 00000002x1 00000003x1 00000004x1 00000005x1 00000006x1"

T.test("MOD-001 opening Clothing and pressing Back changes nothing", function()
    local w = world()
    T.equal(w.labels(), CLOSED)
    falsy(w.pauses("arrows"))
    w.tap("right")
    T.equal(w.labels(), ALL)
    T.truthy(w.pauses("arrows"), "the D-pad belongs to the prompts while they are open")
    w.tap("back")
    T.equal(w.labels(), CLOSED)
    T.equal(w.removes, 0)
    T.equal(w.locker(), "")
    T.equal(#w.clothes.ana, 8)
    falsy(w.pauses("arrows"))
    falsy(w.pauses("back"), "the game has its buttons back, so Pick Up and Loot work")
end)

T.test("MOD-002 taking a jacket reveals the shirt and leaves one jacket in the locker", function()
    local w = world()
    w.tap("right")
    w.tap("up")
    T.equal(w.locker(), "00000001x1")
    T.equal(w.mod.message, "Jacket added to locker")
    w.run(1)
    T.equal(w.labels(), NO_JACKET)
    -- Walk away and come back to the same person.
    w.people.me.x = 50
    w.run(1)
    T.equal(w.labels(), "")
    w.people.me.x = 0
    w.run(1)
    w.tap("right")
    T.equal(w.labels(), NO_JACKET)
    T.equal(w.locker(), "00000001x1")
    T.equal(w.mod.message, nil)
end)

T.test("everything comes off one garment at a time, down to the body", function()
    local w = world()
    w.tap("right")
    for _, arrow in { "up", "up", "right", "down", "left", "left" } do
        w.tap(arrow)
        w.run(0.2)
    end
    T.equal(w.labels(), "")
    T.equal(#w.clothes.ana, 2)
    T.equal(w.locker(), "00000006x1 00000005x1 00000004x1 00000003x1 00000002x1 00000001x1")
end)

T.test("a press started on one person never lands on the next", function()
    local w = world()
    w.people.bo = person({ x = -20, y = 1 })
    w.clothes.bo = outfit()
    w.tap("right")
    w.down = { up = true }
    w.run(0.1)
    w.people.ana.x, w.people.bo.x = 30, 1
    w.run(0.1)
    w.down = {}
    w.run(0.5)
    T.equal(w.labels(), CLOSED)
    T.equal(w.removes, 0)
    T.equal(w.locker(), "")
end)

T.test("holding a button isn't a tap, and aiming hides the prompts", function()
    local w = world()
    w.down = { right = true }
    w.run(1)
    w.down = {}
    w.run(0.1)
    T.equal(w.labels(), CLOSED)
    w.busy = true
    w.run(0.1)
    T.equal(w.labels(), "")
end)

T.test("MOD-010 only adults who can't defend themselves", function()
    for _, case in {
        { ana = person(), shows = true },
        { ana = person({ dead = false, health = 8 }), shows = true },
        { ana = person({ dead = false, health = 150, out_cold = true }), shows = true },
        { ana = cuffed(), shows = true },
        { ana = person({ model = CHILD }), shows = false },
        { ana = person({ model = "" }), shows = false },
        { ana = standing({ cuffed = true, model = CHILD }), shows = false },
        { ana = standing(), shows = false }, -- free, or with their hands up
        { ana = standing({ health = 15, speed = 1.4 }), shows = false },
        { ana = person({ dead = false, health = 20, max_health = 50 }), shows = false },
        { ana = person({ in_vehicle = true }), shows = false },
        { ana = person({ x = 4 }), shows = false },
    } do
        local w = world(case.ana)
        T.equal(string.find(w.labels(), "STRIP ALL", 1, true) ~= nil, case.shows)
    end
end)

T.test("a failed save leaves the garment on, and trying again never makes a second copy", function()
    local w = world()
    w.save_fails = true
    w.tap("right")
    w.tap("up")
    T.equal(w.mod.message, "Couldn’t save clothing.")
    T.equal(w.removes, 0)
    T.equal(#w.clothes.ana, 8)
    w.save_fails = false
    w.tap("up")
    T.equal(w.locker(), "00000001x1")
    T.equal(#w.clothes.ana, 7)
end)

T.test("a garment the game leaves on comes back out of the locker", function()
    local w = world()
    w.keep_on = { ["00000001"] = true }
    w.tap("right")
    w.tap("up")
    w.run(2)
    T.equal(w.locker(), "")
    T.equal(w.labels(), ALL)
    -- The same, with the save failing at the moment it is taken back out.
    w.tap("up")
    w.save_fails = true
    w.run(2)
    T.equal(w.locker(), "00000001x1")
    w.tap("up")
    T.equal(w.mod.message, "Couldn’t save clothing.")
    w.save_fails = false
    w.run(0.2)
    T.equal(w.locker(), "")
end)

T.test("someone the game dresses again loses the garment without a second copy", function()
    local w = world()
    w.tap("right")
    w.tap("up")
    w.run(0.5)
    table.insert(w.clothes.ana, piece("00000001", JACKET))
    w.run(2)
    T.equal(#w.clothes.ana, 7)
    T.equal(w.locker(), "00000001x1")
end)

T.test("loading an earlier save brings back its locker and its people", function()
    local w = world()
    w.tap("right")
    w.tap("up")
    w.run(0.5)
    local saved = w.saved
    w.generation, w.saved = 2, {}
    w.clothes.ana = outfit()
    w.run(1)
    T.equal(w.labels(), "", "waits for the world to settle")
    w.run(Mod.SETTLE_SECONDS)
    T.equal(#w.clothes.ana, 8)
    T.equal(w.locker(), "")
    w.generation, w.saved = 3, saved
    w.run(1)
    T.equal(w.locker(), "00000001x1")
end)

T.test("MOD-003 Strip All takes everything on the ground, on the shoulder and in cuffs", function()
    for _, where in { "ground", "shoulder", "cuffs" } do
        local w = world(if where == "cuffs" then cuffed() else person({ dead = false, out_cold = true }))
        if where == "shoulder" then
            w.carried = "ana"
            w.run(0.5)
        end
        w.press("back", 0.6)
        T.equal(w.removes, 0, "let go too early")
        w.hold("back")
        T.equal(#w.clothes.ana, 2, where .. ": the body stays")
        T.equal(w.locker(), EVERYTHING)
        T.equal(w.mod.message, "6 items added to locker")
        w.run(0.5)
        T.equal(string.find(w.labels(), "CLOTHING", 1, true), nil)
    end
end)

T.test("MOD-002 MOD-003 without the locker, clothes come off and nothing is kept", function()
    local w = world(nil, true)
    w.save_fails = true -- a save the mod can't write must not matter
    w.tap("right")
    w.tap("up")
    T.equal(w.mod.message, "Jacket taken")
    w.run(1)
    T.equal(w.labels(), NO_JACKET)
    w.hold("back")
    T.equal(w.mod.message, "5 items taken")
    T.equal(#w.clothes.ana, 2)
    T.equal(w.locker(), "")
    T.equal(w.saves, 0)

    w = world(nil, true)
    w.keep_on = { ["00000003"] = true }
    w.hold("back")
    w.run(4)
    T.equal(w.mod.message, "Couldn’t take that.")
    T.equal(#w.clothes.ana, 8, "an outfit still goes together or stays together")
end)

T.test("MOD-003 Strip All also works with the garment prompts open", function()
    local w = world()
    w.tap("right")
    w.hold("back")
    T.equal(w.locker(), EVERYTHING)
    T.equal(w.labels(), "")
end)

T.test("MOD-004 Cuff shows from behind with the handcuffs in hand, and turning around cancels it", function()
    local w = world(standing())
    T.equal(w.labels(), "", "no handcuffs")
    w.slot = true
    w.run(0.6)
    T.equal(w.labels(), "", "handcuffs put away")
    w.hand = true
    w.run(0.6)
    T.equal(w.labels(), "hold cuff CUFF")
    T.truthy(w.pauses("cuff"))
    w.tap("cuff")
    T.equal(w.punches, 1, "a tap is still a punch")

    w.down = { cuff = true }
    w.run(0.5)
    w.people.ana.fx = -1
    w.run(0.2)
    T.equal(w.labels(), "")
    w.people.ana.fx = 1
    w.run(1.5)
    w.down = {}
    w.run(0.1)
    T.equal(w.people.ana.cuffed, false, "the old press doesn't count again")

    for _, never in { { alarmed = true }, { active = true }, { mission = true }, { model = CHILD }, { fx = 0, fy = 1 } } do
        w.people.ana = standing(never)
        w.run(0.5)
        T.equal(w.labels(), "")
    end
    w.hold("cuff")
    T.equal(w.people.ana.cuffed, false)
end)

T.test("MOD-005 cuff, walk, stop, lift, put down and uncuff with one pair", function()
    local w = with_cuffs(standing())
    w.hold("cuff")
    w.run(0.6)
    T.equal(w.people.ana.cuffed, true)
    T.equal(w.slot, false, "the pair is on them now")
    T.equal(w.labels(), "walk WALK, hold walk PICK UP, " .. CLOSED .. ", hold cuff UNCUFF")

    w.tap("walk")
    w.people.me.speed = 1.4
    w.run(0.3)
    T.equal(w.order, "walk")
    w.people.me.speed = 4
    w.run(0.3)
    T.equal(w.order, "run")
    w.wall = true
    w.run(0.4)
    T.equal(w.order, "stand", "waits behind a wall")
    w.wall = false
    w.run(0.4)
    w.people.me.speed = 0
    w.run(0.3)
    T.equal(w.order, "stand", "plants their feet with the player")
    w.people.me.speed = 1.4
    w.run(0.3)
    w.tap("walk")
    T.equal(w.order, "stand")
    T.equal(string.sub(w.labels(), 1, 9), "walk WALK")

    w.hold("walk")
    T.equal(w.carried, "ana")
    w.run(0.3)
    T.equal(string.find(w.labels(), "UNCUFF", 1, true), nil, "the game's own Throw and Drop are up now")
    w.carried = nil
    w.run(0.3)

    w.hold("cuff")
    w.run(0.6)
    T.equal(w.people.ana.cuffed, false)
    T.equal(w.order, "go")
    T.equal(w.slot, true)
    T.equal(w.gives, 1)
    T.equal(w.mod.message, "Handcuffs picked up: 1 of 3", "it fell at the player's feet")
    w.run(2)
    T.equal(w.gives, 1)
end)

T.test("cuffs the game won't close stay in the slot", function()
    local w = with_cuffs(standing())
    w.cuff_refused = true
    w.hold("cuff")
    w.run(2.5)
    T.equal(w.mod.message, "Couldn’t cuff them.")
    T.equal(w.slot, true)
    T.equal(w.order, "go", "not left frozen")
end)

T.test("MOD-004 nothing interrupts the cuffing, and they stay put once it is over", function()
    local w = with_cuffs(standing())
    w.press("cuff", 1.2)
    T.equal(w.people.ana.cuffed, true)
    T.equal(w.stands, 0)
    w.run(2)
    T.equal(w.stands, 1)
    w.run(3)
    T.equal(w.stands, 1, "told once")
    -- Knocked out and awake again: they still don't wander off.
    w.people.ana.out_cold, w.people.ana.up = true, false
    w.run(1)
    w.people.ana.out_cold, w.people.ana.up = false, true
    w.run(2)
    T.equal(w.stands, 2)
end)

T.test("MOD-005 people in the player's handcuffs can be freed whatever the game counts them as", function()
    local w = with_cuffs(standing())
    w.hold("cuff")
    w.people.ana.mission = true
    w.run(0.6)
    T.truthy(string.find(w.labels(), "UNCUFF", 1, true))
    w.hold("cuff")
    w.run(0.6)
    T.equal(w.people.ana.cuffed, false)
    w = world(standing({ cuffed = true, mission = true }))
    T.equal(string.find(w.labels(), "UNCUFF", 1, true), nil, "a mission's own prisoner stays in cuffs")
end)

T.test("a slot the game won't change is not asked forever", function()
    local w = with_cuffs(standing())
    w.slot_stuck = true
    w.hold("cuff")
    w.run(10)
    T.equal(w.takes, 6)
    T.equal(w.people.ana.cuffed, true)

    w = world()
    w.slot_stuck, w.start = true, true
    w.run(3)
    T.equal(w.gives, 6)
    T.equal(w.mod.message, "No room for the handcuffs. Free your melee slot.")
    w.run(10)
    T.equal(w.gives, 6, "then only now and then")
    for i = 1, 600 do -- five minutes
        Mod.tick(w.mod, 0.5)
        if i % 10 == 0 then
            vise.wait(0)
        end
    end
    T.equal(w.gives, 16)

    w = world()
    w.slot_stuck, w.start = true, true
    w.run(3)
    w.slot_stuck = false -- they put their bat away
    w.run(16)
    T.equal(w.slot, true)
    T.equal(w.gives, 7)
end)

T.test("someone the police cuffed can be freed, without a pair for the player", function()
    local w = world(cuffed())
    w.hold("cuff")
    w.run(0.6)
    T.equal(w.people.ana.cuffed, false)
    T.equal(w.slot, false, "those were never the player's")
    T.equal(#w.mod.drops.spots, 0)
end)

T.test("up to three pairs are carried, and using one leaves the others", function()
    local w = with_cuffs(standing())
    for i = 1, 3 do
        w.people["cop" .. i] = person({ model = POLICE, x = 5 * i + 5 })
    end
    w.chance = 100
    w.run(0.5)
    T.equal(#w.mod.drops.spots, 3)
    w.people.me.x = 10
    w.run(0.5)
    T.equal(w.mod.message, "Handcuffs picked up: 2 of 3")
    w.people.me.x = 15
    w.run(0.5)
    w.people.me.x = 20
    w.run(0.5)
    T.equal(w.mod.message, "You can only carry 3 handcuffs.")
    T.equal(w.mod.cuffs.count, 3)
    T.equal(#w.mod.drops.spots, 1, "the fourth stays where it is")
    T.equal(w.mod.pair.x, 20)
    w.run(5)
    T.equal(w.mod.message, nil, "said once")
    T.equal(w.gives, 0, "the slot already has one")

    w.people.me.x = 0
    w.run(0.6)
    w.hold("cuff")
    w.run(1)
    T.equal(w.people.ana.cuffed, true)
    T.equal(w.mod.cuffs.count, 2)
    T.equal(w.slot, true, "the next pair is ready")
    T.equal(w.takes, 0)
end)

T.test("a pair never comes back by itself", function()
    local w = with_cuffs(standing())
    w.hold("cuff")
    w.run(1)
    w.people.ana = nil -- they left the area
    w.run(10)
    T.equal(w.slot, false)
    T.equal(w.mod.cuffs.count, 0)

    w = with_cuffs(standing({ x = 1.8 }))
    w.hold("cuff")
    w.run(1)
    w.hold("cuff")
    w.run(3)
    T.equal(w.people.ana.cuffed, false)
    T.equal(w.slot, false, "it lies where they were freed")
    T.equal(#w.mod.drops.spots, 1)
    w.people.ana.x, w.people.me.x = 30, 1.5
    w.run(1)
    T.equal(w.slot, true)
end)

T.test("a pair dropped or swapped away is gone, and the next one takes its place", function()
    local w = with_cuffs()
    w.mod.cuffs.count = 2
    w.run(1)
    w.slot = false
    w.run(1)
    w.slot = true -- only out of sight for a moment
    w.run(3)
    T.equal(w.mod.cuffs.count, 2)
    w.slot = false
    w.run(4)
    T.equal(w.mod.cuffs.count, 1)
    T.equal(w.slot, true)
    w.slot = false
    w.run(4)
    T.equal(w.mod.cuffs.count, 0)
    T.equal(w.slot, false)
end)

T.test("both characters share the pairs", function()
    local w = with_cuffs(standing())
    w.people.lucia = standing({ x = 0 })
    w.people.me.x = 40
    w.player, w.slot = "lucia", false
    w.run(Mod.SETTLE_SECONDS + 1.5)
    T.equal(w.mod.cuffs.count, 1)
    T.equal(w.slot, true)
    w.people.me = nil
    w.hold("cuff")
    w.run(1)
    T.equal(w.mod.cuffs.count, 0)
    -- The first character's slot still has the pair that is on someone now.
    w.people.me, w.player, w.slot = standing({ x = 40 }), "me", true
    w.run(Mod.SETTLE_SECONDS + 1.5)
    T.equal(w.slot, false)
    T.equal(w.mod.cuffs.count, 0)
end)

T.test("MOD-006 the body is built again after the last piece, and only awake people react", function()
    local w = world()
    w.hold("back")
    w.run(1.5)
    T.equal(w.changes, 1)
    T.equal(#w.clothes.ana, 2)
    T.equal(#w.said, 0, "the dead say nothing")
    w = world(person({ dead = false, out_cold = true }))
    w.hold("back")
    w.run(1)
    T.equal(#w.said, 0)
    w = world(cuffed())
    w.tap("right")
    w.tap("up")
    w.tap("up")
    w.run(1)
    T.equal(#w.said, 1, "one line at a time")
end)

T.test("MOD-006 a model with no body under its clothes is given one first", function()
    local w = world()
    w.people.bo, w.clothes.bo = person({ x = -1 }), { piece("00000001", JACKET) }
    w.people.ana = nil
    w.run(1.5)
    T.equal(w.labels(), CLOSED)
    T.equal(#w.clothes.bo, 3)
end)

T.test("MOD-007 switching people mid-hold or a failed save loses nothing", function()
    local w = world()
    w.people.bo, w.clothes.bo = person({ x = -20, y = 1 }), outfit()
    w.down = { back = true }
    w.run(0.6)
    w.people.ana.x, w.people.bo.x = 30, 1
    w.run(1.5)
    w.down = {}
    w.run(0.3)
    T.equal(w.removes, 0)
    w.save_fails = true
    w.hold("back")
    T.equal(w.mod.message, "Couldn’t save clothing.")
    T.equal(#w.clothes.bo, 8)
    w.save_fails = false
    w.hold("back")
    T.equal(w.locker(), EVERYTHING)
end)

T.test("MOD-007 an outfit that only half comes off goes back on", function()
    local w = world()
    w.keep_on = { ["00000003"] = true }
    w.hold("back")
    w.run(4)
    T.equal(w.mod.message, "Couldn’t take that.")
    T.equal(w.locker(), "")
    T.equal(#w.clothes.ana, 8)
end)

T.test("MOD-008 handcuffs belong to the story save they were saved in", function()
    local w = with_cuffs(standing())
    w.run(1)
    local owned = table.clone(w.saved)
    w.hold("cuff")
    w.run(1)
    local worn_by_ana = table.clone(w.saved)

    w.people.ana, w.slot = standing(), false
    w.load(worn_by_ana)
    T.equal(w.slot, false, "she wore the only pair")
    w.load({ [Cuffs.BLOB] = "CHC1 3" })
    T.equal(w.slot, true)
    T.equal(w.mod.cuffs.count, 3)
    w.slot = false
    w.load({})
    T.equal(w.slot, false, "another story has none")
    w.load(owned)
    T.equal(w.slot, true)
end)

T.test("MOD-009 taking one piece from someone carried gives Throw and Drop back after Back", function()
    local w = world(person({ dead = false, out_cold = true }))
    w.carried = "ana"
    w.run(0.5)
    T.equal(w.labels(), CLOSED)
    falsy(w.pauses("carry"))
    w.tap("right")
    T.truthy(w.pauses("carry"))
    w.tap("up")
    T.equal(w.locker(), "00000001x1")
    w.tap("back")
    falsy(w.pauses("carry"))
    falsy(w.pauses("back"))
    T.equal(w.carried, "ana")
end)

T.test("someone who wakes up on the shoulder without cuffs is put down", function()
    for _, wears_cuffs in { false, true } do
        local w = world(person({ dead = false, out_cold = true, cuffed = wears_cuffs }))
        w.carried = "ana"
        w.run(1)
        T.equal(w.carried, "ana")
        w.people.ana.out_cold, w.people.ana.health = false, 150
        w.run(1)
        T.equal(w.carried, if wears_cuffs then "ana" else nil)
    end
end)

T.test("MOD-011 a dead officer's handcuffs go into the slot once", function()
    local w = world(person({ model = POLICE, x = 5 }))
    w.chance = 100
    w.people.ana = standing({ model = POLICE, x = 5 })
    w.load({})
    T.equal(#w.mod.drops.spots, 0, "alive")
    w.people.ana = person({ model = POLICE, x = 5 })
    w.run(0.5)
    T.equal(#w.mod.drops.spots, 1)
    w.people.me.x = 5
    w.run(1)
    T.equal(w.slot, true)
    T.equal(w.gives, 1)
    T.equal(#w.mod.drops.spots, 0)
    w.run(2)
    T.equal(w.gives, 1, "one roll for each officer")

    w = world(standing({ model = POLICE, x = 5 }))
    w.people.ana = person({ model = POLICE, x = 5 })
    w.run(0.5)
    T.equal(#w.mod.drops.spots, 0, "a chance of 0 never drops")
    w = world(standing({ x = 5 }))
    w.chance = 100
    w.people.ana = person({ x = 5 })
    w.run(0.5)
    T.equal(#w.mod.drops.spots, 0, "only officers")
end)

T.test("MOD-011 an officer the game leaves at a little health drops handcuffs too", function()
    local w = world(standing({ model = POLICE, x = 5 }))
    w.chance = 100
    w.people.ana = person({ model = POLICE, x = 5, dead = false, health = 60, out_cold = true })
    w.run(0.5)
    T.equal(#w.mod.drops.spots, 0, "only knocked out")
    w.people.ana.health = 8
    w.run(0.5)
    T.equal(#w.mod.drops.spots, 1)
end)

T.test("MOD-011 dropped handcuffs are labelled, stay with the body and need the player beside them", function()
    local w = world(standing({ model = POLICE, x = 5 }))
    w.chance = 100
    w.people.ana = person({ model = POLICE, x = 5 })
    w.run(0.5)
    T.equal(w.mod.pair.x, 5)
    w.people.ana.x = 7 -- slid down some steps
    w.run(0.5)
    T.equal(w.mod.pair.x, 7)
    w.people.ana = nil -- the game cleared the body away
    w.run(0.5)
    T.equal(w.mod.pair.x, 7)
    w.people.me.x, w.people.me.z = 7, 4
    w.run(0.5)
    T.equal(w.slot, false, "a floor above")
    w.people.me.z = 1
    w.run(1)
    T.equal(w.slot, true)
    T.equal(w.mod.pair, nil)

end)

T.test("the testing option keeps one pair in the slot", function()
    local w = world(standing())
    w.start = true
    w.run(2)
    T.equal(w.gives, 1)
    w.hand = true
    w.run(0.6)
    w.hold("cuff")
    w.run(2)
    T.equal(w.people.ana.cuffed, true)
    T.equal(w.gives, 1, "not another while someone wears it")
end)

T.test("nothing shows and nothing happens behind another screen", function()
    local w = with_cuffs(person())
    w.down = { back = true, cuff = true }
    for _ = 1, 40 do
        Mod.tick(w.mod, 0.05, true)
    end
    T.equal(Mod.view(w.mod), nil)
    T.equal(w.removes, 0)
end)

T.test("a person with no body under their clothes keeps them, accessories aside", function()
    local list = Garments.list({ piece("00000001", JACKET), piece("00000007", HAT), piece("00000008", "FFFFFFFF") })
    T.equal(#list, 1)
    T.equal(list[1].label, "HAT")
end)

T.test("garments keep their arrow while others come and go", function()
    local pieces = outfit()
    table.insert(pieces, piece("00000007", HAT))
    local slots = Garments.assign(Garments.list(pieces))
    T.equal(slots.up.label, "JACKET")
    T.equal(slots.left.label, "SHOES")
    table.remove(pieces, 5) -- pants: the hat moves into the free spot
    slots = Garments.assign(Garments.list(pieces), slots)
    T.equal(slots.right.label, "HAT")
    T.equal(slots.up.label, "JACKET")
end)

T.test("two buttons at once do one thing", function()
    local slots = Garments.assign(Garments.list(outfit()))
    local flow = Flow.new()
    Flow.step(flow, 0, "ana", slots, { right = true })
    Flow.step(flow, 0.1, "ana", slots, {})
    Flow.step(flow, 0.2, "ana", slots, { up = true, back = true })
    local action = Flow.step(flow, 0.3, "ana", slots, {})
    T.equal(action and action.kind, "take")
    T.equal(flow.open, true)
end)
