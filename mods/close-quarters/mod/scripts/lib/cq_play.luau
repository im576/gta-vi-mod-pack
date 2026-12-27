--!strict
-- What the player does during a scene: the buttons, the camera, Line Up and the hints.
-- cq_scene plays the clips; `game` is cq_game, or a fake in the tests.
local Camera = require("cq_camera")
local Hold = require("mk_hold")
local Looks = require("cq_looks")
local People = require("cq_people")
local Saves = require("cq_saves")
local Scene = require("cq_scene")

export type Buttons = { [string]: boolean }
export type Play = {
    game: any,
    scene: Scene.Scene,
    camera: Camera.Camera,
    saves: Saves.Saves,
    looks: Looks.Looks,
    walls: () -> boolean,
    hide: () -> boolean,
    say: (string) -> (),
    me_health: number,
    them_health: number,
    was: Buttons,
    leave: Hold.Hold,
    square: Hold.Hold,
    line_up: string?, -- "both" or "them" while lining up
    pace_in: number,
    hints: number, -- seconds left to show every control
    filming: boolean,
}

local Play = {}

local HINTS = 6
local PACE_EVERY = 0.35
local BLEND_IN, BLEND_OUT = 700, 350 -- milliseconds
local SLIDE, SPIN = 0.35, 40 -- Line Up: metres and degrees a second
-- What to tell the player when a scene ends by itself.
local WHY: { [string]: string } = {
    ["couldn't get there"] = "Couldn’t get there.",
    ["not loaded"] = "The game didn’t load that one. Try again.",
    ["moved away"] = "The scene was interrupted.",
    ["alarmed"] = "They stopped. Something scared them.",
}

function Play.new(o: {
    game: any, scene: Scene.Scene, saves: Saves.Saves, looks: Looks.Looks, walls: () -> boolean, hide: () -> boolean,
    say: (string) -> (), me: People.Person, them: People.Person,
}): Play
    return {
        game = o.game, scene = o.scene, camera = Camera.new(o.scene.anchor.heading + 150), saves = o.saves, looks = o.looks,
        walls = o.walls, hide = o.hide, say = o.say, me_health = o.me.health, them_health = o.them.health,
        was = {}, leave = Hold.new(), square = Hold.new(), line_up = nil, pace_in = 0, hints = HINTS, filming = false,
    }
end

local function change_clothes(play: Play)
    if Looks.busy(play.looks) then
        return
    end
    local scene = play.scene
    local look = Looks.next(Looks.get(play.looks, scene.me))
    local told = false
    for _, ped in { scene.me, scene.them } do
        Looks.set(play.looks, ped, look, function(ok, why)
            if not told then
                told = true
                play.say(if ok then Looks.LABELS[look] else why or Looks.MISSING)
            end
        end)
    end
end

local function line_up(play: Play, dt: number, buttons: Buttons, sticks: any, tapped: (string) -> boolean)
    local scene, who = play.scene, play.line_up :: string
    local function way(plus: string, minus: string): number
        return (if buttons[plus] then 1 else 0) - (if buttons[minus] then 1 else 0)
    end
    -- The stick moves them the way it points on screen.
    local shown = play.camera.shown
    local turn = math.rad((if shown then shown.yaw else play.camera.yaw) - scene.anchor.heading)
    local ahead = sticks.ly * math.cos(turn) + sticks.lx * math.sin(turn)
    local side = sticks.lx * math.cos(turn) - sticks.ly * math.sin(turn)
    Scene.shift(scene, who, ahead * SLIDE * dt, side * SLIDE * dt, way("up", "down") * SLIDE * 0.6 * dt, way("left", "right") * SPIN * dt)
    if tapped("square") then
        play.line_up = if who == "both" then "them" else "both"
    elseif tapped("triangle") then
        Scene.reset_shift(scene)
    elseif tapped("cross") or tapped("circle") then
        play.line_up = nil
        Saves.keep_nudge(play.saves, Scene.key(scene), scene.nudge)
        play.say("Saved for this position and place.")
    end
end

local function controls(play: Play, dt: number, buttons: Buttons, sticks: any, tapped: (string) -> boolean)
    local scene = play.scene
    local position = Scene.position(scene)
    if tapped("right") then
        Scene.turn_page(scene, 1)
    elseif tapped("left") then
        Scene.turn_page(scene, -1)
    elseif tapped("up") then
        change_clothes(play)
    elseif tapped("down") then
        play.say(if Saves.toggle_favourite(play.saves, position.id) then "Added to favorites." else "Removed from favorites.")
    elseif tapped("R2") then
        Scene.react(scene)
    elseif tapped("R3") then
        Camera.next(play.camera)
    elseif tapped("L3") then
        Scene.freeze(scene)
    elseif tapped("triangle") then
        Scene.finish(scene)
    end
    play.pace_in -= dt
    if sticks.ly == 0 or play.camera.preset == "studio" then
        play.pace_in = 0
    elseif play.pace_in <= 0 then
        play.pace_in = PACE_EVERY
        Scene.set_pace(scene, if sticks.ly > 0 then 1 else -1)
    end
    local square = Hold.step(play.square, dt, if Scene.playing(scene) then position.id else nil, buttons.square == true)
    if square == "tap" then
        Scene.swap(scene)
    elseif square == "held" then
        play.line_up = "both"
    end
    if Hold.step(play.leave, dt, "leave", buttons.circle == true) == "held" then
        Scene.leave(scene)
    end
end

local function film(play: Play, dt: number, buttons: Buttons, sticks: any)
    local game, scene, camera = play.game, play.scene, play.camera
    local mine, theirs = game.head(scene.me), game.head(scene.them)
    if mine == nil or theirs == nil then
        return
    end
    local zoom = (if buttons.L1 then 1 else 0) - (if buttons.R1 then 1 else 0)
    local free = play.line_up == nil -- Line Up has the left stick
    Camera.steer(camera, {
        lx = if free then sticks.lx else 0, ly = if free then sticks.ly else 0, rx = sticks.rx, ry = sticks.ry, zoom = zoom,
    }, dt)
    local pose = Camera.pose(camera, mine, theirs)
    if play.walls() and (camera.preset == "orbit" or camera.preset == "close") then
        pose = Camera.pull_in(pose, theirs, function(x, y, z)
            return game.clear(scene.them, x, y, z)
        end)
    end
    local shown = Camera.show(camera, pose, dt)
    if not play.filming then
        play.filming = game.camera_on(shown, BLEND_IN)
    end
    game.camera_set(shown)
end

-- One tick. Answers true once the scene is over.
function Play.tick(play: Play, dt: number, me: People.Person?, them: People.Person?, story: boolean): boolean
    local game, scene = play.game, play.scene
    local why = People.trouble(me, play.me_health) or People.trouble(them, play.them_health)
        or (if story then "story" elseif game.wanted(scene.me) then "wanted" else nil)
    if why then
        Scene.stop(scene, why)
    elseif me and them then
        local buttons, sticks = game.buttons(), game.sticks()
        local function tapped(name: string): boolean
            return buttons[name] == true and not play.was[name]
        end
        game.pause_all()
        for name in buttons do
            if tapped(name) then
                play.hints = HINTS
            end
        end
        play.hints -= dt
        if play.line_up then
            line_up(play, dt, buttons, sticks, tapped)
        else
            controls(play, dt, buttons, sticks, tapped)
        end
        play.was = buttons
        Scene.tick(scene, dt, me, them)
        if scene.phase ~= "walk" and scene.phase ~= "done" then
            film(play, dt, buttons, sticks)
        end
    end
    if scene.phase ~= "done" then
        return false
    end
    game.camera_off(BLEND_OUT)
    local line = if scene.why then WHY[scene.why] else nil
    if line then
        play.say(line)
    end
    return true
end

-- Ends it now, for a mod reload or a lost player.
function Play.stop(play: Play, why: string)
    Scene.stop(play.scene, why)
    play.game.camera_off(BLEND_OUT)
end

-- The controls for the corner. After a few quiet seconds only Leave stays.
function Play.rows(play: Play): { any }
    local scene = play.scene
    if scene.phase == "walk" or scene.phase == "load" then
        return { { button = "circle", label = "CANCEL", ring = Hold.progress(play.leave) } }
    elseif play.line_up then
        return {
            { button = "LS", label = "MOVE" },
            { button = "up", label = "UP AND DOWN" },
            { button = "right", label = "TURN" },
            { button = "square", label = if play.line_up == "both" then "MOVING BOTH" else "MOVING PARTNER" },
            { button = "triangle", label = "RESET" },
            { button = "cross", label = "SAVE" },
        }
    end
    local leave = { button = "circle", label = "LEAVE", ring = Hold.progress(play.leave) }
    if play.hide() and play.hints < HINTS - 1.5 then
        return if Hold.is_holding(play.leave) then { leave } else {}
    elseif play.hints <= 0 then
        return { leave }
    end
    local rows: { any } = {
        { button = "right", label = "POSITION " .. scene.at .. "/" .. #scene.list },
        { button = "LS", label = if play.camera.preset == "studio" then "MOVE CAMERA" else "PACE" },
        { button = "R3", label = Camera.LABELS[play.camera.preset] },
        { button = "L3", label = if scene.frozen then "UNFREEZE" else "FREEZE" },
        { button = "up", label = "CLOTHES" },
    }
    local position = Scene.position(scene)
    table.insert(rows, { button = "down", label = if play.saves.favourites[position.id] then "FAVORITED" else "FAVORITE" })
    if position.beats then
        table.insert(rows, { button = "R2", label = "KISS" })
    end
    table.insert(rows, {
        button = "square", label = if Scene.can_swap(scene) then "SWAP / LINE UP" else "LINE UP", ring = Hold.progress(play.square),
    })
    if Scene.can_finish(scene) then
        table.insert(rows, { button = "triangle", label = "FINISH" })
    end
    table.insert(rows, leave)
    return rows
end

return Play
