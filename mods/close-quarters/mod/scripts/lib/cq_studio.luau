--!strict
-- The cameras outside scenes. Tap R3 where the game locks its own camera (showers, tattoo
-- chairs, mirrors) to circle freely; hold R3 on foot to fly the camera anywhere.
-- `game` is cq_game, or a fake in the tests.
local Camera = require("cq_camera")
local Hold = require("mk_hold")
local Wash = require("cq_wash")

export type Studio = {
    game: any,
    mode: "off" | "orbit" | "fly",
    camera: Camera.Camera,
    hold: Hold.Hold,
    was: { [string]: boolean },
    look_in: number,
    unlocked: boolean, -- the game has its own camera here
    shower: boolean,
    wash: number,
    wash_clip: { any }?,
    collision: boolean,
    walls: () -> boolean, -- the setting to start with
    on_shower: (ped: string) -> (),
}

local Studio = {}

local EVERY = 0.4
local BLEND = 350 -- milliseconds back to the game's view
local TURN = 120
local SPEEDS = { 0.5, 1, 2, 4, 8, 16 }

function Studio.new(game: any, walls: () -> boolean, on_shower: (ped: string) -> ()): Studio
    return {
        game = game, mode = "off", camera = Camera.new(0), hold = Hold.new(), was = {}, look_in = 0,
        unlocked = false, shower = false, wash = 0, wash_clip = nil, collision = false, walls = walls, on_shower = on_shower,
    }
end

local function edge(studio: Studio, buttons: { [string]: boolean }, name: string): boolean
    return buttons[name] == true and not studio.was[name]
end

function Studio.off(studio: Studio, player: string?)
    if studio.mode == "off" then
        return
    end
    local clip = studio.wash_clip
    if player then
        if studio.mode == "fly" then
            studio.game.freeze(player, false)
        end
        if clip then
            studio.game.stop_clip(player, clip[1], clip[2], 0.3)
        end
    end
    studio.wash_clip, studio.wash = nil, 0
    studio.mode = "off"
    studio.game.camera_off(BLEND)
end

local function on(studio: Studio, player: string, mode: "orbit" | "fly")
    local view = studio.game.view()
    if view == nil or not studio.game.camera_on(view, BLEND) then
        return
    end
    local camera = Camera.new(view.yaw)
    camera.shown = table.clone(view)
    camera.fly = table.clone(view)
    if mode == "fly" then
        camera.preset = "studio"
        camera.fly.roll = 0
        studio.game.freeze(player, true)
    else
        camera.pitch, camera.far = math.clamp(view.pitch, -60, 20), 2
    end
    studio.camera, studio.mode, studio.collision = camera, mode, studio.walls()
end

local function clip_seen(studio: Studio, player: string): boolean
    for _, clip in Wash.seen do
        if studio.game.playing(player, clip[1], clip[2]) then
            return true
        end
    end
    return false
end

local function look_around(studio: Studio, player: string, interior: number)
    studio.shower = interior ~= 0 and (clip_seen(studio, player) or (studio.shower and studio.wash_clip ~= nil))
    -- A fixed camera inside, with no cutscene running: a chair, a mirror, a booth.
    studio.unlocked = studio.shower or (interior ~= 0 and (studio.mode == "orbit" or studio.game.own_camera()))
    if studio.shower then
        studio.on_shower(player)
    end
end

local function next_wash(studio: Studio, player: string, male: boolean)
    local clips: { { any } } = if male then Wash.m else Wash.f
    studio.wash = studio.wash % #clips + 1
    local clip = clips[studio.wash]
    studio.game.load(clip[1])
    studio.game.play(player, clip[1], clip[2], { loop = true, blend = 0.4 })
    studio.wash_clip = clip
end

local function orbit(studio: Studio, dt: number, player: string, male: boolean, buttons: { [string]: boolean }, sticks: any)
    local zoom = (if buttons.L2 then 1 else 0) - (if buttons.R2 then 1 else 0)
    Camera.steer(studio.camera, { lx = 0, ly = 0, rx = sticks.rx, ry = sticks.ry, zoom = zoom }, dt)
    if studio.shower then
        studio.game.pause("arrows")
        if sticks.lx ~= 0 then
            studio.game.turn(player, -sticks.lx * TURN * dt)
        end
        if edge(studio, buttons, "right") then
            next_wash(studio, player, male)
        end
    end
    local head = studio.game.head(player)
    if head == nil then
        Studio.off(studio, player)
        return
    end
    local pose = Camera.around(studio.camera, head)
    if studio.collision then
        pose = Camera.pull_in(pose, head, function(x, y, z)
            return studio.game.clear(player, x, y, z)
        end)
    end
    studio.game.camera_set(Camera.show(studio.camera, pose, dt))
end

local function change_speed(studio: Studio, by: number)
    local at = table.find(SPEEDS, studio.camera.speed) or 3
    studio.camera.speed = SPEEDS[math.clamp(at + by, 1, #SPEEDS)]
end

local function fly(studio: Studio, dt: number, player: string, buttons: { [string]: boolean }, sticks: any)
    local camera = studio.camera
    studio.game.pause_all()
    if edge(studio, buttons, "circle") then
        Studio.off(studio, player)
        return
    end
    if edge(studio, buttons, "left") then
        change_speed(studio, -1)
    elseif edge(studio, buttons, "right") then
        change_speed(studio, 1)
    elseif edge(studio, buttons, "square") then
        studio.collision = not studio.collision
    end
    local function way(plus: string, minus: string): number
        return (if buttons[plus] then 1 else 0) - (if buttons[minus] then 1 else 0)
    end
    local before = table.clone(camera.fly)
    Camera.fly(camera, {
        ahead = sticks.ly, side = sticks.lx, up = way("R2", "L2"), turn = -sticks.rx, tilt = sticks.ry,
        roll = way("R1", "L1"), zoom = way("down", "up"),
    }, dt)
    if studio.collision and not studio.game.clear(player, camera.fly.x, camera.fly.y, camera.fly.z) then
        camera.fly.x, camera.fly.y, camera.fly.z = before.x, before.y, before.z
    end
    local shown = Camera.show(camera, camera.fly, dt)
    studio.game.camera_set(shown)
    studio.game.camera_focus(shown)
end

-- `free` is false during missions, scenes and anything else the camera must stay out of.
function Studio.tick(studio: Studio, dt: number, player: string, male: boolean, free: boolean, interior: number, buttons: { [string]: boolean }, sticks: any)
    if not free then
        Studio.off(studio, player)
        studio.unlocked, studio.shower = false, false
        studio.was = buttons
        return
    end
    studio.look_in -= dt
    if studio.look_in <= 0 then
        studio.look_in = EVERY
        look_around(studio, player, interior)
        if studio.mode == "orbit" and not studio.shower and interior == 0 then
            Studio.off(studio, player)
        end
    end
    local pressed = Hold.step(studio.hold, dt, studio.mode, buttons.R3 == true)
    if pressed == "tap" then
        if studio.mode ~= "off" then
            Studio.off(studio, player)
        elseif studio.unlocked then
            on(studio, player, "orbit")
        end
    elseif pressed == "held" and studio.mode == "off" then
        on(studio, player, "fly")
    end
    if studio.mode == "orbit" then
        orbit(studio, dt, player, male, buttons, sticks)
    elseif studio.mode == "fly" then
        fly(studio, dt, player, buttons, sticks)
    end
    studio.was = buttons
end

-- What to show in the corner.
function Studio.rows(studio: Studio): { any }
    if studio.mode == "fly" then
        return {
            { button = "square", label = if studio.collision then "COLLISION ON" else "COLLISION OFF" },
            { button = "right", label = "SPEED " .. studio.camera.speed },
            { button = "up", label = "ZOOM" },
            { button = "R1", label = "ROLL" },
            { button = "circle", label = "EXIT CAMERA" },
        }
    elseif studio.mode == "orbit" then
        local rows: { any } = { { button = "R3", label = "GAME CAMERA" } }
        if studio.shower then
            table.insert(rows, 1, { button = "right", label = "WASH" })
            table.insert(rows, 1, { button = "LS", label = "TURN" })
        end
        return rows
    elseif studio.unlocked then
        return { { button = "R3", label = "FREE CAMERA" } }
    end
    return {}
end

return Studio
