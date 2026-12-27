-- The mod's separate parts: places, spacing, saves and the camera.
local T = require("vise_test")
local Actions = require("cq_actions")
local Camera = require("cq_camera")
local Nudge = require("cq_nudge")
local Rapport = require("cq_rapport")
local Saves = require("cq_saves")
local Scene = require("cq_scene")
local Spots = require("cq_spots")

-- A straight thing `far` metres ahead (north) and `high` metres tall.
local function barrier(far: number, high: number)
    return function(yaw: number, ahead: number, up: number): boolean
        return ahead * math.cos(math.rad(yaw)) < far or up > high
    end
end

T.test("tells a bench, a railing and a wall apart by their height, and which way is out", function()
    for _, case in { { 0.5, "bench" }, { 1.1, "rail" }, { 2.5, "wall" } } :: { any } do
        local place, reach, out = Spots.edge(barrier(0.8, case[1]), 0)
        T.equal(place, case[2])
        T.near(reach, 0.8, 0.08)
        T.near(math.abs(out), 180, 4, "back towards the player")
    end
    T.equal((Spots.edge(barrier(5, 2), 0)), nil, "too far")
    local post = function(yaw: number, ahead: number, _: number): boolean
        return math.abs(yaw) > 10 or ahead < 0.8
    end
    T.equal((Spots.edge(post, 0)), nil, "a post isn't a wall")
end)

T.test("stands beside a vehicle on the player's side, or at its front and back", function()
    local car = { x = 0, y = 0, heading = 0 }
    local x, _, heading = Spots.beside(car, 1.4, 0.2)
    T.truthy(x > 0.9)
    T.near(heading, -90, 0.01, "facing away from the door")
    x, _, heading = Spots.beside(car, -1.4, 0.2)
    T.truthy(x < -0.9)
    T.near(heading, 90, 0.01)
    local _, front, out = Spots.beside(car, 0.1, 2.7)
    T.truthy(front > 2.2)
    T.near(out, 0, 0.01)
end)

T.test("every piece of furniture has a place in the book and a sensible size", function()
    T.truthy(#Spots.MODELS > 50)
    for _, model in Spots.MODELS do
        T.equal(#model.key, 16)
        T.truthy(model.half < 4)
    end
end)

T.test("saves survive a restart, and nonsense in them is ignored", function()
    local kept: any = {}
    local store = { get = function(k) return kept[k] end, set = function(k, v) kept[k] = v end }
    local saves = Saves.load(store)
    T.equal(Saves.toggle_favourite(saves, "a"), true)
    T.equal(Saves.toggle_favourite(saves, "b"), true)
    T.equal(Saves.toggle_favourite(saves, "a"), false)
    local nudge = Nudge.new()
    Nudge.move(nudge.them, 0.25, -0.1, 0.05, 30)
    Saves.keep_nudge(saves, "bed1/bed", nudge)
    T.equal(Saves.learn_shower(saves, { x = 1, y = 2, z = 3, heading = 90 }), true)
    T.equal(Saves.learn_shower(saves, { x = 1.5, y = 2, z = 3, heading = 90 }), false, "the same one")
    local again = Saves.load(store)
    T.equal(again.favourites.b, true)
    T.equal(again.favourites.a, nil)
    T.near(Saves.nudge(again, "bed1/bed").them.ahead, 0.25, 0.001)
    T.near(Saves.nudge(again, "bed1/bed").them.turn, 30, 0.001)
    T.equal(#again.showers, 1)
    T.equal(Nudge.is_none(Saves.nudge(again, "other/bed")), true)
    for name in kept do
        kept[name] = "=;,,nan;x=1,2;" .. string.rep("9", 40)
    end
    local broken = Saves.load(store)
    T.equal(next(broken.nudges), nil)
    T.equal(#broken.showers, 0)
    for i = 1, 100 do
        Saves.keep_nudge(saves, "place" .. i, nudge)
        Saves.toggle_favourite(saves, "f" .. i)
    end
    T.truthy(#kept.line_ups < 4000 and #kept.favourites < 4000, "stays small")
end)

T.test("the spacing comes from the clips, or from the mod when the game ignores theirs", function()
    local at: any = {}
    local game: any = setmetatable({}, { __index = function() return function() return true end end })
    game.play = function(ped, _, _, how) at[ped] = how.at return true end
    local position: any = {
        id = "x", style = "lying_tame", places = { "ground" }, roles = "any", dict = "d", loop = { "a", "b", 4000 },
    }
    local scene = Scene.new({
        game = game, me = "me", them = "them", me_male = true, anchor = { place = "ground", x = 0, y = 0, z = 0, heading = 0 },
        list = { position }, at = 1, nudge_for = Nudge.new, random = math.random, log = function() end,
    })
    local me: any, them: any = { x = 0, y = 0, z = 1 }, { x = 0.6, y = 0, z = 1 }
    for _ = 1, 40 do
        Scene.tick(scene, 0.05, me, them)
    end
    T.equal(scene.spread, false)
    T.near(at.me.x, at.them.x, 0.001, "one shared origin")

    scene = Scene.new({
        game = game, me = "me", them = "them", me_male = true, anchor = { place = "ground", x = 0, y = 0, z = 0, heading = 0 },
        list = { position }, at = 1, nudge_for = Nudge.new, random = math.random, log = function() end,
    })
    for _ = 1, 40 do
        Scene.tick(scene, 0.05, me, me) -- both on the same point: the clips' spacing was ignored
    end
    T.equal(scene.spread, true)
    T.truthy(math.abs(at.me.x - at.them.x) > 0.2, "the mod spreads them")
end)

T.test("the camera circles both heads, stops at walls and never jumps", function()
    local mine, theirs = { x = 0, y = 0, z = 1.6 }, { x = 0.4, y = 0, z = 1.5 }
    local camera = Camera.new(0)
    for _, preset in Camera.PRESETS do
        camera.preset = preset
        local pose = Camera.pose(camera, mine, theirs)
        for _, value in pose :: any do
            T.truthy(value == value and math.abs(value) < 1000)
        end
    end
    camera.preset = "orbit"
    local pose = Camera.pose(camera, mine, theirs)
    local fx, fy = Camera.forward(pose.pitch, pose.yaw)
    T.truthy((0.2 - pose.x) * fx + (0 - pose.y) * fy > 0, "looks at them")
    local near = Camera.pull_in(pose, theirs, function(_, y) return y > -1 end)
    T.truthy(near.y > -1.01)
    local shown = Camera.show(camera, pose, 0.05)
    local far = table.clone(pose)
    far.x += 10
    T.truthy(Camera.show(camera, far, 0.016).x < pose.x + 3, "glides")
    T.truthy(shown)
end)

T.test("the lists fit the person", function()
    local rapport = Rapport.new()
    local actions = Actions.new({}, rapport, function() return 0 end, function() return false end)
    local function has(id: string, with: boolean): boolean
        for _, item in Actions.list(actions, "p", false, with) do
            if item.id == id then
                return true
            end
        end
        return false
    end
    T.equal(has("let_go", false), false)
    T.equal(has("let_go", true), true)
    T.equal(has("shove", true), false)
    T.equal(Rapport.ask(rapport, "p", 1, 0), "yes")
    T.equal(Rapport.ask(rapport, "p", 1, 0), "wait")
    Rapport.tick(rapport, 5)
    T.equal(Rapport.ask(rapport, "p", 1, 0), "yes")
    T.equal(has("hands", false), true)
    Rapport.spoil(rapport, "p")
    T.equal(has("hands", false), false)
    Rapport.tick(rapport, 5)
    T.equal(Rapport.ask(rapport, "p", 1, 0), "over")
end)
