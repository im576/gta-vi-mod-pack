-- The whole mod in a made-up world: scenes, cameras and people on the street (CQ-001 to CQ-017).
local T = require("vise_test")
local Book = require("cq_book")
local Looks = require("cq_looks")
local Mod = require("cq_mod")
local Scene = require("cq_scene")
local Spots = require("cq_spots")
local Voice = require("cq_voice")
local Wash = require("cq_wash")

local function model(name: string): string
    return string.sub(vise.mm3_64(name), 3)
end
local JASON, LUCIA = "C2EF4E3028B7EF11", "0D55AC9A19F4487A"
local ADULT, POLICE, CHILD =
    model("a_m_y_kl_genpop_casual_mixed_mid_00"), model("s_m_x_kl_policedispatch_00"), model("cs_tomas_kid")
local STEP = 0.05

-- A piece of furniture of one kind from the mod's own list.
local function furniture(kind: string): string
    for _, entry in Spots.MODELS do
        if entry.kind == kind then
            return entry.key
        end
    end
    error("no furniture of kind " .. kind)
end

local function person(over: any): any
    local p = {
        x = 0, y = 0, z = 1, fx = 0, fy = 1, speed = 0, health = 200, max_health = 200, dead = false, model = ADULT,
        male = false, in_vehicle = false, cuffed = false, cold = false, ragdoll = false, down = false, alarmed = false,
        population = 4, carried = false,
    }
    for key, value in over or {} do
        p[key] = value
    end
    return p
end

local looks = Looks.new() -- one for every test: a script can only listen so often
local asked: { any } = {}
vise.events.on(Looks.ASK, function(payload)
    table.insert(asked, payload)
end)

local function world(over: any?): any
    local w: any = {
        people = { me = person({ model = JASON, male = true }) }, partner = nil, hands = 9, story = false, interior = 0,
        armed = false, sprint = false, wanted = false, object = nil, car = nil, open = true, water = 0, own = false,
        buttons = {}, sticks = { lx = 0, ly = 0, rx = 0, ry = 0 }, camera = nil, clips = {}, playing = {}, said = {}, voices = {}, chatter = false, calls = {},
        kept = {}, roll = 0, loaded = true, joins = true, lines = {},
        settings = { instant = false, dress = false, walls = true, hide = false, report = false },
    }
    for key, value in over or {} do
        w[key] = value
    end
    local function note(name: string)
        w.calls[name] = (w.calls[name] or 0) + 1
    end
    local game: any = {}
    function game.player() return if w.gone then nil else "me" end
    function game.partner() return w.partner end
    function game.person(ped) return w.people[ped] end
    function game.nearby(_, reach)
        local found = {}
        local me = w.people.me
        for ped, p in w.people do
            local away = math.sqrt((p.x - me.x) ^ 2 + (p.y - me.y) ^ 2)
            if ped ~= "me" and away <= reach then
                table.insert(found, { ped = ped, away = away })
            end
        end
        table.sort(found, function(a, b) return a.away < b.away end)
        return found
    end
    function game.head(ped)
        local p = w.people[ped]
        return if p then { x = p.x, y = p.y, z = p.z + 0.65 } else nil
    end
    function game.hands_apart() return w.hands end
    function game.sees() return true end
    function game.focused(ped) return w.focus == ped end
    function game.armed() return w.armed end
    function game.sprinting() return w.sprint end
    function game.wanted() return w.wanted end
    function game.story() return w.story end
    function game.interior() return w.interior end
    function game.object(_, _, _, _, key) return if w.object and w.object.key == key then w.object else nil end
    function game.vehicle() return w.car end
    function game.clear(ped, x, y, z)
        return if type(w.open) == "function" then w.open(x, y, z) else w.open and z > 0
    end
    function game.water() return w.water end
    function game.walk(ped, x, y, z)
        note("walk")
        if not w.stuck then
            w.people[ped].x, w.people[ped].y = x, y
        end
    end
    function game.put(ped, x, y, z, degrees)
        w.people[ped].x, w.people[ped].y, w.people[ped].z = x, y, z
    end
    function game.beside() return true end
    function game.hold_hands(ped)
        note("hold_hands")
        if w.joins then
            w.hands = 0.1
        end
    end
    function game.let_go(ped) note("let_go") w.hands = 9 end
    function game.load() return w.loaded end
    function game.play(ped, dict, clip, how)
        table.insert(w.clips, { ped = ped, dict = dict, clip = clip, how = how })
        w.playing[ped] = { dict = dict, clip = clip, how = how }
        return true
    end
    function game.playing(ped, dict, clip) return w.clip ~= nil and w.clip[1] == dict and w.clip[2] == clip end
    function game.stop(ped) w.playing[ped] = nil end
    function game.stop_clip(ped) w.playing[ped] = nil note("stop_clip") end
    function game.speak(ped, line, to)
        local has = w.voices[ped]
        if has and not has[line] then
            return false
        end
        table.insert(w.said, { ped = ped, line = line, to = to })
        return true
    end
    function game.speaking(ped) return w.talking == ped end
    function game.conversation() return w.chatter end
    function game.buttons() return table.clone(w.buttons) end
    function game.sticks() return table.clone(w.sticks) end
    function game.view() return { x = 0, y = -3, z = 1.6, pitch = 0, roll = 0, yaw = 0, fov = 50 } end
    function game.own_camera() return w.own and w.camera == nil end
    function game.camera_on(pose) w.camera = table.clone(pose) note("camera_on") return true end
    function game.camera_set(pose) w.camera = table.clone(pose) end
    function game.camera_off(ms) if w.camera then w.blend = ms end w.camera = nil end
    function game.freeze(_, on) w.frozen = on end
    for _, name in { "look", "face", "stand", "turn", "collide", "calm", "flinch", "fight", "flee", "wander", "follow", "walk_together", "pause", "pause_all", "camera_focus" } do
        game[name] = function(what) note(name) note(name .. " " .. tostring(what)) end
    end
    local settings: any = {}
    for name in w.settings do
        settings[name] = function() return w.settings[name] end
    end
    table.clear(looks.on)
    table.clear(looks.waiting)
    looks.answered = false
    w.looks = looks
    w.mod = Mod.new({
        game = game, settings = settings, looks = w.looks, random = function() return w.roll end,
        store = { get = function(k) return w.kept[k] end, set = function(k, v) w.kept[k] = v end },
        log = function(line) table.insert(w.lines, line) end,
    })
    w.mod.settled = Mod.SETTLE_SECONDS
    w.mod.player = "me"
    return w
end

-- A script may only do so much per tick, so long waits are spread over a few of the runner's.
local since = 0
local function run(w: any, seconds: number)
    for _ = 1, math.ceil(seconds / STEP - 0.001) do
        since += 1
        if since % 12 == 0 then
            T.wait(0)
        end
        Mod.tick(w.mod, STEP)
    end
end

local function tap(w: any, name: string)
    w.buttons[name] = true
    run(w, 0.1)
    w.buttons[name] = nil
    run(w, 0.1)
end

local function hold(w: any, name: string, seconds: number?)
    w.buttons[name] = true
    run(w, seconds or 1.2)
    w.buttons[name] = nil
    run(w, 0.1)
end

-- Every label on screen, for searching.
local function shown(w: any): string
    local view = Mod.view(w.mod)
    local all = {}
    for _, rows in { view.rows or {}, view.corner } :: { any } do
        for _, row in rows do
            table.insert(all, row.label)
        end
    end
    for _, label in view.labels or {} do
        table.insert(all, label)
    end
    return table.concat(all, "|")
end

local function sees(w: any, label: string, yes: boolean, message: string?)
    T.equal(string.find(shown(w), label, 1, true) ~= nil, yes, message or (label .. " in: " .. shown(w)))
end

-- Jason holding Lucia's hand on open ground, or by something.
local function couple(over: any?): any
    local w = world(over)
    w.people.lucia = person({ model = LUCIA, x = 0.6, population = 7 })
    w.partner = "lucia"
    w.hands = 0.1
    run(w, 2)
    return w
end

local function start(over: any?): any
    local w = couple(over)
    hold(w, "right")
    run(w, 1.5)
    T.truthy(w.mod.play, "a scene is running")
    return w
end

local function finish_clip(w: any)
    run(w, 40)
end

-- Someone on the street a metre and a half ahead, with L2 held.
local function street(over: any?, who: any?): any
    local w = world(over)
    w.people.sam = person(who or {})
    w.people.sam.y = w.people.sam.y + 1.5
    w.buttons.L2 = true
    run(w, 0.5)
    return w
end

local function receptive(over: any?, who: any?): any
    local w = street(over, who)
    for _ = 1, 2 do
        tap(w, "triangle")
        run(w, 5)
    end
    return w
end

local function pick(w: any, label: string)
    hold(w, "triangle")
    for _ = 1, 12 do
        local view = Mod.view(w.mod)
        if view.labels and view.labels[view.chosen :: number] == label then
            tap(w, "cross")
            return
        end
        tap(w, "down")
    end
    T.fail("no " .. label .. " in " .. shown(w))
end

-- Scenes ------------------------------------------------------------------------------------

T.test("CQ-005 walking past furniture, a wall or open ground alone shows nothing", function()
    local lounger = { key = furniture("L"), x = 0, y = 1, z = 0, heading = 0 }
    for _, over in { {}, { object = lounger }, { car = { x = 1.2, y = 0, heading = 0, boat = false, taken = false, speed = 0 } } } :: { any } do
        local w = world(over)
        run(w, 4)
        sees(w, "START SCENE", false)
        T.equal(w.calls.pause, nil, "the D-pad stays the game's")
    end
    local w = world({ object = lounger })
    w.people.lucia = person({ model = LUCIA, x = 0.6 })
    w.partner = "lucia"
    run(w, 4)
    sees(w, "START SCENE", false, "beside her but not holding hands")
end)

T.test("CQ-006 holding hands pins the prompt to a lounger or flat ground, and holding right starts", function()
    local w = couple({ object = { key = furniture("L"), x = 0.4, y = 0.8, z = 0, heading = 30 } })
    run(w, 6)
    sees(w, "START SCENE", true)
    local view = Mod.view(w.mod)
    T.near(view.x, 0.4, 0.01)
    T.near(view.y, 0.8, 0.01)
    T.truthy(w.calls["pause arrows"] > 0)
    tap(w, "right")
    T.equal(w.mod.play, nil, "a tap isn't enough")
    hold(w, "right")
    T.truthy(w.mod.play)
    T.equal(w.mod.play.scene.anchor.place, "lounger")
    run(w, 1)
    T.truthy(#w.clips >= 2, "both are moving")
    T.equal(w.clips[1].dict, w.clips[2].dict)
    T.truthy(w.clips[1].clip ~= w.clips[2].clip)

    w = couple()
    sees(w, "START SCENE", true, "flat ground")
end)

T.test("CQ-007 at home a nearby partner is enough, and further away they can be called over", function()
    local home = { interior = 5, object = { key = furniture("B"), x = 0, y = 1, z = 0, heading = 0 } }
    local w = couple(home)
    w.hands = 9
    run(w, 6)
    sees(w, "START SCENE", true)
    w.people.lucia.x = 8
    run(w, 1)
    sees(w, "CALL OVER", true)
    hold(w, "right")
    T.equal(w.calls.walk ~= nil, true)
    run(w, 1)
    T.truthy(w.mod.play, "it starts once they are there")

    w = couple(home)
    w.hands = 9
    w.interior = 0
    run(w, 6)
    sees(w, "START SCENE", false, "outdoors it takes hands")
end)

T.test("CQ-008 the left stick changes the pace, the right one turns the camera, nobody walks off", function()
    local w = start()
    local scene, camera = w.mod.play.scene, w.mod.play.camera
    run(w, 30)
    T.equal(scene.phase, "loop")
    w.sticks.ly = 1
    run(w, 1)
    T.equal(scene.pace, #Scene.PACES)
    T.near(w.playing.me.how.rate, 1.4, 0.001)
    T.near(w.playing.lucia.how.rate, 1.4, 0.001)
    w.sticks.ly = -1
    run(w, 2)
    T.equal(scene.pace, 1)
    w.sticks.ly, w.sticks.rx = 0, 1
    local yaw = camera.yaw
    run(w, 0.5)
    T.truthy(math.abs(camera.yaw - yaw) > 20)
    T.truthy(w.calls.pause_all > 100)
end)

T.test("CQ-009 right and left go through the positions and wrap around", function()
    local w = start()
    run(w, 30)
    local scene = w.mod.play.scene
    local first, count = scene.at, #scene.list
    T.truthy(count > 1)
    tap(w, "right")
    run(w, 1)
    T.equal(scene.at, first % count + 1)
    tap(w, "left")
    run(w, 1)
    T.equal(scene.at, first)
    for _ = 1, count do
        tap(w, "right")
        run(w, 0.3)
    end
    T.equal(scene.at, first, "all the way round")
    sees(w, "POSITION " .. first .. "/" .. count, true)
end)

T.test("a position the game won't load is skipped, and a scene that can't load says so", function()
    local w = start()
    run(w, 30)
    local scene = w.mod.play.scene
    w.loaded = false
    local at = scene.at
    tap(w, "right")
    run(w, 20)
    T.equal(scene.at, at, "stays where it was")
    T.truthy(w.mod.play)

    w = couple({ loaded = false })
    hold(w, "right")
    run(w, 25)
    T.equal(w.mod.play, nil)
    T.equal(w.camera, nil)
end)

T.test("CQ-010 holding Circle leaves, keeps what they took off and offers Get Dressed", function()
    local w = start()
    run(w, 30)
    asked = {}
    tap(w, "up")
    T.equal(#asked, 2, "both of them")
    T.equal(asked[1].look, "partial")
    T.equal(#asked[1].ped, 4, "the handle in hex")
    for _, one in table.clone(asked) do
        vise.events.emit(Looks.REPLY, { id = one.id, ok = true })
    end
    tap(w, "circle")
    T.truthy(w.mod.play, "a tap doesn't leave")
    hold(w, "circle")
    finish_clip(w)
    T.equal(w.mod.play, nil)
    T.equal(Looks.get(w.looks, "me"), "partial")
end)

T.test("CQ-010 Get Dressed shows for ten seconds outdoors and dresses both", function()
    local w = start()
    run(w, 30)
    w.looks.on.me, w.looks.on.lucia = "nude", "nude"
    w.hands = 9
    w.buttons.circle = true
    run(w, 1.2)
    w.buttons.circle = nil
    for _ = 1, 400 do
        if w.mod.play == nil then
            break
        end
        run(w, 0.1)
    end
    run(w, 0.2)
    sees(w, "GET DRESSED", true)
    asked = {}
    hold(w, "up")
    T.equal(#asked, 2)
    T.equal(asked[1].look, "clothed")
    for _, one in table.clone(asked) do
        vise.events.emit(Looks.REPLY, { id = one.id, ok = true })
    end
    run(w, 0.2)
    sees(w, "GET DRESSED", false)
    w.looks.on.me = "nude"
    run(w, 11)
    sees(w, "GET DRESSED", false, "only for a while")
end)

T.test("Auto-dress puts the clothes back by itself", function()
    local w = start()
    w.settings.dress = true
    run(w, 30)
    w.looks.on.me, w.looks.on.lucia = "partial", "partial"
    asked = {}
    w.wanted = true
    run(w, 0.2)
    T.equal(w.mod.play, nil)
    T.equal(#asked, 2)
end)

T.test("without Clothing & Handcuffs the clothes stay on and the player is told why", function()
    local w = start()
    run(w, 30)
    tap(w, "up")
    run(w, 8.5)
    T.equal(Mod.view(w.mod).message, Looks.MISSING)
    T.equal(Looks.get(w.looks, "me"), "clothed")
end)

T.test("CQ-017 L3 freezes the picture while the camera keeps turning", function()
    local w = start()
    run(w, 30)
    local play = w.mod.play
    tap(w, "L3")
    T.truthy(w.playing.me.how.rate < 0.01)
    local t = play.scene.t
    w.sticks.rx = 1
    local yaw = play.camera.yaw
    run(w, 1)
    T.near(play.scene.t, t, 0.01)
    T.truthy(play.camera.yaw ~= yaw)
    tap(w, "L3")
    T.truthy(w.playing.me.how.rate > 0.5)
end)

T.test("R3 goes through five views, and Studio flies with the left stick", function()
    local w = start()
    run(w, 30)
    local play = w.mod.play
    local seen = {}
    for _ = 1, 5 do
        seen[play.camera.preset] = true
        tap(w, "R3")
    end
    local count = 0
    for _ in seen do
        count += 1
    end
    T.equal(count, 5)
    for _ = 1, 4 do
        tap(w, "R3")
    end
    T.equal(play.camera.preset, "studio")
    local pace, y = play.scene.pace, w.camera.y
    w.sticks.ly = 1
    run(w, 1)
    T.equal(play.scene.pace, pace)
    T.truthy(math.abs(w.camera.y - y) + math.abs(w.camera.x) > 0.3)
end)

T.test("CQ-019 Line Up moves one or both and is remembered for that place", function()
    local w = start()
    run(w, 30)
    local play = w.mod.play
    hold(w, "square")
    T.equal(play.line_up, "both")
    sees(w, "MOVING BOTH", true)
    w.buttons.up = true
    run(w, 1)
    w.buttons.up = nil
    T.truthy(play.scene.nudge.both.up > 0.1)
    tap(w, "square")
    T.equal(play.line_up, "them")
    w.sticks.lx = 1
    run(w, 1)
    w.sticks.lx = 0
    local moved = play.scene.nudge.them
    T.truthy(math.abs(moved.side) + math.abs(moved.ahead) > 0.2)
    tap(w, "cross")
    T.equal(play.line_up, nil)
    T.truthy(w.kept.line_ups)
    T.truthy(w.mod.play, "still in the scene")
end)

T.test("favourites are kept and start first", function()
    local w = start()
    run(w, 30)
    tap(w, "right")
    run(w, 1)
    local scene = w.mod.play.scene
    local id = Scene.position(scene).id
    tap(w, "down")
    T.equal(w.kept.favourites, id)
    local again = couple({ kept = w.kept })
    hold(again, "right")
    run(again, 1)
    T.equal(Scene.position(again.mod.play.scene).id, id)
end)

T.test("CQ-016 every place has scenes for a man and a woman, two men and two women", function()
    local places = { "bed", "lounger", "towel", "sofa", "bench", "shower", "water", "counter", "vehicle", "rail", "wall", "ground" }
    for _, place in places do
        for _, pair in { { true, false }, { false, true }, { true, true }, { false, false } } do
            T.truthy(#Book.list(place, pair[1], pair[2]) > 0, place)
        end
    end
    for _, position in Book.all() do
        for _, place in position.places do
            T.truthy(table.find(places, place), position.id .. " at " .. place)
        end
        local clips = { position.loop }
        for _, moves in { position.into or {}, position.back or {}, position.beats or {}, position.leave or {}, position.quick or {}, position.finish or {} } :: { any } do
            for _, move in moves do
                table.insert(clips, move)
            end
        end
        for _, move in clips do
            T.truthy(#move[1] > 0 and #move[2] > 0 and move[3] > 0, position.id)
            for i = 1, 2 do
                T.equal(string.find(move[i], "_vic") or string.find(move[i], "crawling") or string.find(Book.dict(position, move), "ie_sexrb"), nil, position.id)
            end
        end
    end
end)

T.test("finishing plays the story's own ending once and then lets go", function()
    local w = start({ interior = 5, object = { key = furniture("B"), x = 0, y = 1, z = 0, heading = 0 } })
    run(w, 30)
    local scene = w.mod.play.scene
    for _ = 1, #scene.list do
        if Scene.can_finish(scene) then
            break
        end
        tap(w, "right")
        run(w, 1)
        run(w, 20)
    end
    T.truthy(Scene.can_finish(scene))
    tap(w, "R2") -- the full controls come back with any button
    run(w, 5)
    sees(w, "FINISH", true)
    tap(w, "triangle")
    T.equal(scene.after, "done")
    run(w, 60)
    T.equal(w.mod.play, nil)
    T.equal(w.camera, nil)
    T.equal(w.blend, 350)
end)

T.test("CQ-021 a scene stops at once when either of them is hurt, frightened, cuffed or gone", function()
    for _, change in { { health = 150 }, { alarmed = true }, { cuffed = true }, { ragdoll = true }, { cold = true }, { dead = true }, { model = CHILD } } :: { any } do
        for _, who in { "me", "lucia" } do
            local w = start()
            run(w, 3)
            for key, value in change do
                w.people[who][key] = value
            end
            run(w, 0.1)
            T.equal(w.mod.play, nil, who)
            T.equal(w.camera, nil)
            T.equal(w.playing.me, nil)
            T.equal(w.playing.lucia, nil)
        end
    end
    for _, flag in { "story", "wanted" } do
        local w = start()
        w[flag] = true
        run(w, 1)
        T.equal(w.mod.play, nil, flag)
    end
    local w = start()
    w.people.lucia = nil
    run(w, 0.1)
    T.equal(w.mod.play, nil)
    w = start()
    w.gone = true
    run(w, 0.1)
    T.equal(w.mod.play, nil)
    T.equal(w.camera, nil)
end)

T.test("a partner who can't get there ends it without jumping anyone across the street", function()
    local w = couple({ stuck = true })
    hold(w, "right")
    w.people.lucia.x = 30
    run(w, 10)
    T.equal(w.mod.play, nil)
    T.near(w.people.lucia.x, 30, 0.1)
end)

-- Cameras -----------------------------------------------------------------------------------

T.test("CQ-001 CQ-002 the shower: R3 frees the camera, the stick turns them, right changes the clip", function()
    local w = world({ interior = 5, own = true })
    w.clip = Wash.seen[1]
    run(w, 1)
    sees(w, "FREE CAMERA", true)
    tap(w, "R3")
    T.truthy(w.camera)
    w.sticks.lx, w.sticks.rx = 1, 1
    local x = w.camera.x
    run(w, 1)
    T.truthy(w.calls.turn > 5)
    T.truthy(math.abs(w.camera.x - x) > 0.3)
    w.sticks.lx, w.sticks.rx = 0, 0
    tap(w, "right")
    T.equal(w.playing.me.dict, Wash.m[1][1])
    T.truthy(w.kept.showers, "the shower is learned")
    tap(w, "R3")
    T.equal(w.camera, nil)
    T.equal(w.blend, 350)
    T.equal(w.playing.me, nil)
end)

T.test("CQ-003 a tattoo chair's camera is freed and the menu's buttons are left alone", function()
    local w = world({ interior = 9, own = true })
    run(w, 1)
    sees(w, "FREE CAMERA", true)
    tap(w, "R3")
    w.sticks.rx = 1
    run(w, 1)
    T.truthy(w.camera)
    T.equal(w.calls.pause, nil)
    T.equal(w.calls.pause_all, nil)
    w.interior = 0
    run(w, 1)
    T.equal(w.camera, nil, "walking out gives the camera back")
end)

T.test("CQ-004 holding R3 flies the camera without a leash, through walls if wanted, and exits cleanly", function()
    local w = world({ interior = 9 })
    w.settings.walls = false
    w.open = false
    run(w, 1)
    hold(w, "R3")
    T.truthy(w.camera)
    T.equal(w.frozen, true)
    w.sticks.ly = 1
    run(w, 12)
    T.truthy(math.sqrt(w.camera.x ^ 2 + w.camera.y ^ 2) > 15, "no leash")
    local before = w.camera.y
    tap(w, "square")
    run(w, 2)
    local stopped = w.camera.y
    run(w, 1)
    T.near(w.camera.y, stopped, 0.3, "collision holds it")
    T.truthy(before ~= nil)
    tap(w, "circle")
    T.equal(w.camera, nil)
    T.equal(w.frozen, false)
end)

T.test("the camera goes away by itself for a mission, a wanted level, damage or a load", function()
    for _, change in { "story", "wanted", "hurt", "gone" } do
        local w = world()
        run(w, 1)
        hold(w, "R3")
        T.truthy(w.camera)
        if change == "hurt" then
            w.people.me.health = 150
        else
            w[change] = true
        end
        run(w, 1)
        T.equal(w.camera, nil, change)
    end
end)

-- People ------------------------------------------------------------------------------------

T.test("CQ-011 L2 shows the prompts, holding Triangle opens the list, the D-pad scrolls, Cross picks", function()
    local w = street()
    local view = Mod.view(w.mod)
    T.equal(view.rows, nil, "nothing beside the person until the list is open")
    T.equal(#view.corner, 2)
    T.equal(view.corner[1].label, "FLIRT")
    T.equal(view.corner[2].label, "ACTIONS")
    T.truthy(view.corner[2].ring)
    hold(w, "triangle")
    view = Mod.view(w.mod)
    T.near(view.y, w.people.sam.y, 0.01, "the list stays beside them")
    sees(w, "FLIRT", false)
    T.equal(view.labels[1], "COMPLIMENT")
    T.equal(view.chosen, 1)
    tap(w, "down")
    T.equal(Mod.view(w.mod).chosen, 2)
    tap(w, "up")
    tap(w, "up")
    T.equal(Mod.view(w.mod).chosen, #view.labels, "wraps")
    tap(w, "circle")
    T.equal(Mod.view(w.mod).labels, nil)
    pick(w, "STRIKE A POSE")
    run(w, 1)
    T.equal(w.clips[1].ped, "me")
    T.equal(#w.clips, 1)
    w.buttons.L2 = nil
    run(w, 5)
    T.equal(shown(w), "")
end)

-- Who said something fitting which moment, in order.
local function heard(w: any): string
    local all = {}
    for _, said in w.said do
        local name = "?"
        for _, lines in Voice.LINES do
            for _, list in { lines.best, lines.last } do
                for _, line in list do
                    if Voice.number(line) == said.line then
                        name = line
                    end
                end
            end
        end
        table.insert(all, said.ped .. " " .. name)
    end
    return table.concat(all, ", ")
end

T.test("CQ-022 the names give the numbers the game's own scripts use", function()
    for name, number in {
        greet_friendly = 0x9123729A, thanks_compliment = 0x5D3AF41E, generic_not_impressed = 0x7378B521,
        whats_your_problem = 0x03D9E730, just_leave_me = 0x72B2D12F, goodbye_response = 0x9AE2B3FC,
    } :: { [string]: number } do
        T.equal(Voice.number(name), number, name)
    end
end)

T.test("CQ-022 a line is asked for the way the game's own scripts do", function()
    local to = T.handle(7)
    local request = Voice.request(Voice.number("greet_friendly"), to)
    for at, value in {
        [0x10] = 0x9123729A, [0x14] = 0, [0x18] = 0xFFFFFFFF, [0x1C] = 0xA7D938A5, [0x24] = 4, [0x28] = 2,
        [0x40] = 2, [0x44] = 0x00010101,
    } do
        T.equal(buffer.readu32(request, at), value, string.format("at %x", at))
    end
    T.equal(buffer.readstring(request, 0x2C, 16), to)
end)

T.test("CQ-022 both of them use their own voice, and the answer fits how it went", function()
    local w = street()
    tap(w, "triangle")
    run(w, 5)
    T.equal(heard(w), "me generic_impressed, sam thanks_compliment")
    T.equal(w.said[1].to, "sam")
    T.equal(w.said[2].to, "me")

    w = street({ roll = 0.99 })
    tap(w, "triangle")
    run(w, 5)
    T.equal(heard(w), "me greet_player_nice_outfit, sam thanks_wary")

    w = street()
    pick(w, "TRASH TALK")
    run(w, 5)
    T.equal(heard(w), "me insult_generic, sam whats_your_problem")

    w = street()
    pick(w, "SHOULDER CHECK")
    run(w, 5)
    T.equal(heard(w), "sam defensive_shove")
end)

T.test("CQ-022 taking a hand gets a yes, letting go a goodbye", function()
    local w = receptive()
    w.said = {}
    pick(w, "HOLD HANDS")
    run(w, 4)
    T.equal(heard(w), "me lets_do_this, sam agree_friendly")
    w.said = {}
    pick(w, "LET GO")
    run(w, 1)
    T.equal(heard(w), "sam goodbye_friendly")
end)

T.test("CQ-022 a voice without the first line uses the next, and one with none stays quiet", function()
    local w = street({ voices = { me = { [Voice.number("greet_friendly")] = true }, sam = {} } })
    tap(w, "triangle")
    run(w, 5)
    T.equal(heard(w), "me greet_friendly")
    T.truthy(#w.clips >= 2, "they still gesture")
    sees(w, "FLIRT", false)
    sees(w, "TEASE", true)
end)

T.test("CQ-022 nobody answers over the player, for five seconds at most", function()
    local w = street()
    w.talking = "me"
    tap(w, "triangle")
    run(w, 3)
    T.equal(#w.said, 1)
    w.talking = nil
    run(w, 0.2)
    T.equal(#w.said, 2)

    w = street()
    w.talking = "me"
    tap(w, "triangle")
    run(w, 6)
    T.equal(#w.said, 2)
end)

T.test("CQ-022 nobody knocked out answers, nobody talks over the story, and running off ends it", function()
    for _, state in { "cold", "dead", "alarmed" } do
        local w = street()
        tap(w, "triangle")
        run(w, 0.8)
        w.people.sam[state] = true
        run(w, 5)
        T.equal(#w.said, 1, state)
        T.equal(w.mod.actions.busy_with, nil, state)
    end
    local down = street()
    pick(down, "SHOULDER CHECK")
    down.people.sam.cold = true
    run(down, 3)
    T.equal(#down.said, 0, "knocked out by the shove")

    local w = street({ chatter = true })
    tap(w, "triangle")
    run(w, 5)
    T.equal(#w.said, 0)

    w = receptive()
    w.said = {}
    pick(w, "FOLLOW ME")
    w.sprint = true
    run(w, 1)
    w.sprint = false
    run(w, 4)
    T.equal(#w.said, 1, "no late answer")
end)

T.test("CQ-012 two that go well open Pull Close, Hold Hands and Follow Me", function()
    local w = street()
    hold(w, "triangle")
    sees(w, "HOLD HANDS", false)
    tap(w, "circle")
    tap(w, "triangle")
    run(w, 5)
    hold(w, "triangle")
    sees(w, "TEASE", true)
    sees(w, "HOLD HANDS", false)
    tap(w, "circle")
    tap(w, "triangle")
    run(w, 5)
    hold(w, "triangle")
    for _, label in { "PULL CLOSE", "HOLD HANDS", "FOLLOW ME" } do
        sees(w, label, true)
    end
end)

T.test("CQ-020 two noes are final for the session, whatever the settings say", function()
    local w = street({ roll = 0.99 })
    for _ = 1, 2 do
        tap(w, "triangle")
        run(w, 5)
    end
    w.roll = 0
    w.settings.instant = true
    sees(w, "FLIRT", false)
    hold(w, "triangle")
    for _, label in { "COMPLIMENT", "CHECK OUT", "TEASE", "HOLD HANDS", "FOLLOW ME" } do
        sees(w, label, false)
    end
end)

T.test("a stranger who holds hands can start a scene, and walks on with the player afterwards", function()
    local w = receptive()
    pick(w, "HOLD HANDS")
    w.buttons.L2 = nil
    run(w, 2)
    T.equal(w.mod.company.ped, "sam")
    sees(w, "START SCENE", true)
    hold(w, "right")
    run(w, 5)
    T.truthy(w.mod.play)
    hold(w, "circle")
    run(w, 40)
    T.equal(w.mod.play, nil)
    T.equal(w.mod.company.ped, "sam")
    T.truthy(w.calls.hold_hands >= 2)
end)

T.test("no hands that really touch, no scene", function()
    local w = receptive({ joins = false })
    pick(w, "HOLD HANDS")
    w.buttons.L2 = nil
    run(w, 3)
    sees(w, "START SCENE", false)
end)

T.test("CQ-013 a shove staggers them, they never come round, and only a street person can be shoved", function()
    local w = street({ roll = 0.9 })
    pick(w, "SHOULDER CHECK")
    run(w, 3)
    T.equal(w.calls.flinch, 1)
    T.equal(w.calls.flee, 1)
    T.equal(w.calls.fight, nil)
    w.people.sam.alarmed = false
    hold(w, "triangle")
    sees(w, "COMPLIMENT", false)

    w = street({ roll = 0 })
    pick(w, "SHOULDER CHECK")
    run(w, 3)
    T.equal(w.calls.fight, 1)
end)

T.test("CQ-014 aiming, running, being hurt or wanted closes everything and lets go", function()
    for _, change in { "armed", "sprint", "wanted", "hurt" } do
        local w = receptive()
        pick(w, "HOLD HANDS")
        run(w, 1)
        hold(w, "triangle")
        T.truthy(Mod.view(w.mod).labels)
        if change == "hurt" then
            w.people.me.health = 150
        else
            w[change] = true
        end
        run(w, 0.1)
        T.equal(Mod.view(w.mod).labels, nil, change)
        T.equal(w.mod.company.ped, nil, change)
        T.truthy(w.calls.let_go > 0)
        T.equal(shown(w), "")
    end
end)

T.test("someone following keeps up when the player runs", function()
    local w = receptive()
    pick(w, "FOLLOW ME")
    w.sprint = true
    w.people.me.speed = 5
    run(w, 2)
    T.equal(w.mod.company.ped, "sam")
    T.truthy(w.calls.follow >= 2)
end)

T.test("someone following is let go when the player is wanted or gets into a vehicle", function()
    for _, change in { "wanted", "vehicle" } do
        local w = receptive()
        pick(w, "FOLLOW ME")
        run(w, 1)
        T.equal(w.mod.company.ped, "sam", change)
        if change == "wanted" then
            w.wanted = true
        else
            w.people.me.in_vehicle = true
        end
        run(w, 0.2)
        T.equal(w.mod.company.ped, nil, change)
    end
end)

T.test("CQ-015 children, unknown models, story people and missions never get a prompt", function()
    for _, who in { { model = CHILD }, { model = "" }, { model = "0123456789ABCDEF" }, { population = 7 }, { population = 8 }, { population = 0 } } :: { any } do
        local w = street({ settings = { instant = true, dress = false, walls = true, hide = false, report = false } }, who)
        run(w, 1)
        T.equal(shown(w), "")
        hold(w, "triangle")
        T.equal(shown(w), "")
    end
    -- Even as "partner", or holding hands.
    for _, key in { CHILD, "", ADULT } do
        local w = couple()
        w.people.lucia.model = key
        run(w, 1)
        sees(w, "START SCENE", false)
        hold(w, "right")
        T.equal(w.mod.play, nil)
    end
end)

T.test("CQ-018 nobody cuffed, knocked out, hurt, frightened, lying down or dead is offered anything", function()
    for _, state in { "cuffed", "cold", "ragdoll", "down", "alarmed", "dead", "carried", "in_vehicle", "weak" } do
        local w = street({ settings = { instant = true, dress = false, walls = true, hide = false, report = false } })
        local c = couple()
        for _, p in { w.people.sam, c.people.lucia } do
            if state == "weak" then
                p.health = 60
            else
                p[state] = true
            end
        end
        run(w, 1)
        run(c, 1)
        T.equal(shown(w), "", state)
        sees(c, "START SCENE", false, state)
        hold(c, "right")
        T.equal(c.mod.play, nil, state)
    end
end)

T.test("CQ-018 letting someone out of handcuffs doesn't win them over", function()
    local w = receptive()
    w.people.sam.cuffed = true
    run(w, 1)
    w.people.sam.cuffed = false
    w.settings.instant = true
    run(w, 1)
    sees(w, "FLIRT", false)
    hold(w, "triangle")
    sees(w, "HOLD HANDS", false)
end)

T.test("someone cuffed while holding hands is let go and can't be in a scene", function()
    local w = receptive()
    pick(w, "HOLD HANDS")
    run(w, 1)
    w.people.sam.cuffed = true
    w.buttons.L2 = nil
    run(w, 1)
    T.equal(w.mod.company.ped, nil)
    w.people.sam.cuffed = false
    w.hands = 0.1
    run(w, 1)
    sees(w, "START SCENE", false)
end)

T.test("the police take a compliment and nothing else", function()
    local w = street(nil, { model = POLICE })
    hold(w, "triangle")
    T.equal(#Mod.view(w.mod).labels, 1)
    tap(w, "cross")
    run(w, 5)
    tap(w, "triangle")
    run(w, 5)
    hold(w, "triangle")
    T.equal(#Mod.view(w.mod).labels, 1)
end)

T.test("nothing happens while a save loads, in a mission or in a vehicle", function()
    for _, change in { "loading", "story", "vehicle", "dead" } do
        local w = street()
        if change == "loading" then
            w.mod.settled = 0
        elseif change == "story" then
            w.story = true
        elseif change == "vehicle" then
            w.people.me.in_vehicle = true
        else
            w.people.me.dead = true
        end
        run(w, 0.6)
        T.equal(shown(w), "", change)
        hold(w, "triangle")
        T.equal(shown(w), "", change)
    end
end)
