--!strict
-- Where the mod's camera is and what it looks at. Angles are degrees here; the game's camera
-- calls take radians, and cq_game converts. Game-independent.
export type Point = { x: number, y: number, z: number }
export type Pose = { x: number, y: number, z: number, pitch: number, roll: number, yaw: number, fov: number }
export type Sticks = { lx: number, ly: number, rx: number, ry: number, zoom: number }
export type Fly = { ahead: number, side: number, up: number, turn: number, tilt: number, roll: number, zoom: number }
export type Camera = {
    preset: string,
    yaw: number,
    pitch: number,
    far: number, -- metres from what it circles
    look_yaw: number, -- away from the other person, for the shoulder and first-person views
    look_pitch: number,
    fly: Pose, -- the free camera
    speed: number, -- metres a second
    shown: Pose?, -- after smoothing
}

local Camera = {}

Camera.PRESETS = { "orbit", "close", "shoulder", "first", "studio" }
Camera.LABELS = {
    orbit = "ORBIT", close = "CLOSE-UP", shoulder = "OVER THE SHOULDER", first = "FIRST PERSON", studio = "STUDIO",
}
local TURN, TILT = 110, 75 -- degrees a second
local NEAREST, FARTHEST = 0.5, 6
local ORBIT_FOV, CLOSE_FOV, FIRST_FOV = 45, 32, 62
Camera.FOV_MIN, Camera.FOV_MAX = 10, 110
local SMOOTH = 9
local ROLL, ZOOM = 45, 25

function Camera.new(yaw: number): Camera
    return {
        preset = "orbit", yaw = yaw, pitch = -10, far = 2.8, look_yaw = 0, look_pitch = 0,
        fly = { x = 0, y = 0, z = 0, pitch = 0, roll = 0, yaw = yaw, fov = 50 },
        speed = 2, shown = nil,
    }
end

function Camera.forward(pitch: number, yaw: number): (number, number, number)
    local p, y = math.rad(pitch), math.rad(yaw)
    return -math.sin(y) * math.cos(p), math.cos(y) * math.cos(p), math.sin(p)
end

-- The pitch and yaw that look from one point to another.
function Camera.aim(from: Point, to: Point): (number, number)
    local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
    local flat = math.sqrt(dx * dx + dy * dy)
    return math.deg(math.atan2(dz, flat)), math.deg(math.atan2(-dx, dy))
end

function Camera.next(camera: Camera)
    local at = table.find(Camera.PRESETS, camera.preset) or 1
    camera.preset = Camera.PRESETS[at % #Camera.PRESETS + 1]
    camera.look_yaw, camera.look_pitch = 0, 0
    if camera.preset == "studio" and camera.shown then
        camera.fly = table.clone(camera.shown)
    end
end

local function wrap(angle: number): number
    return (angle + 180) % 360 - 180
end

-- The sticks around a scene. `zoom` is -1 (closer) to 1. Only the studio view uses the left one.
function Camera.steer(camera: Camera, sticks: Sticks, dt: number)
    if camera.preset == "studio" then
        Camera.fly(camera, {
            ahead = sticks.ly - sticks.zoom, side = sticks.lx, up = 0,
            turn = -sticks.rx, tilt = sticks.ry, roll = 0, zoom = 0,
        }, dt)
        return
    elseif camera.preset == "shoulder" or camera.preset == "first" then
        camera.look_yaw = math.clamp(camera.look_yaw - sticks.rx * TURN * dt, -100, 100)
        camera.look_pitch = math.clamp(camera.look_pitch + sticks.ry * TILT * dt, -60, 60)
        return
    end
    camera.yaw = wrap(camera.yaw - sticks.rx * TURN * dt)
    camera.pitch = math.clamp(camera.pitch + sticks.ry * TILT * dt, -80, 35)
    camera.far = math.clamp(camera.far * (1 + sticks.zoom * 1.5 * dt), NEAREST, FARTHEST)
end

-- The free camera: every number is -1 to 1.
function Camera.fly(camera: Camera, move: Fly, dt: number)
    local at = camera.fly
    at.yaw = wrap(at.yaw + move.turn * TURN * dt)
    at.pitch = math.clamp(at.pitch + move.tilt * TILT * dt, -89, 89)
    at.roll = wrap(at.roll + move.roll * ROLL * dt)
    at.fov = math.clamp(at.fov + move.zoom * ZOOM * dt, Camera.FOV_MIN, Camera.FOV_MAX)
    local fx, fy, fz = Camera.forward(at.pitch, at.yaw)
    local y = math.rad(at.yaw)
    local step = camera.speed * dt
    at.x += (fx * move.ahead + math.cos(y) * move.side) * step
    at.y += (fy * move.ahead + math.sin(y) * move.side) * step
    at.z += (fz * move.ahead + move.up) * step
end

local function middle(a: Point, b: Point, lower: number): Point
    return { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, z = (a.z + b.z) / 2 - lower }
end

local function circle(camera: Camera, focus: Point, far: number, fov: number): Pose
    local fx, fy, fz = Camera.forward(camera.pitch, camera.yaw)
    return {
        x = focus.x - fx * far, y = focus.y - fy * far, z = focus.z - fz * far,
        pitch = camera.pitch, roll = 0, yaw = camera.yaw, fov = fov,
    }
end

-- Where the camera should be for two heads. `mine` is the player's.
function Camera.pose(camera: Camera, mine: Point, theirs: Point): Pose
    local preset = camera.preset
    if preset == "studio" then
        return table.clone(camera.fly)
    elseif preset == "close" then
        return circle(camera, middle(mine, theirs, 0.05), math.max(NEAREST, camera.far * 0.42), CLOSE_FOV)
    elseif preset == "orbit" then
        return circle(camera, middle(mine, theirs, 0.35), camera.far, ORBIT_FOV)
    end
    local pitch, yaw = Camera.aim(mine, theirs)
    local fx, fy, fz = Camera.forward(math.clamp(pitch, -60, 60), yaw)
    local rx, ry = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
    local back, right, up, fov = -0.1, 0, 0.02, FIRST_FOV
    if preset == "shoulder" then
        back, right, up, fov = 0.55, 0.3, 0.12, ORBIT_FOV
    end
    return {
        x = mine.x - fx * back + rx * right,
        y = mine.y - fy * back + ry * right,
        z = mine.z - fz * back + up,
        pitch = math.clamp(pitch + camera.look_pitch, -85, 85),
        roll = 0,
        yaw = wrap(yaw + camera.look_yaw),
        fov = fov,
    }
end

-- Circles one person, for the unlocked cameras.
function Camera.around(camera: Camera, head: Point): Pose
    return circle(camera, { x = head.x, y = head.y, z = head.z - 0.35 }, camera.far, ORBIT_FOV)
end

-- Eases what is shown towards `pose`, so changing the view glides.
function Camera.show(camera: Camera, pose: Pose, dt: number): Pose
    local shown = camera.shown
    if shown == nil then
        local first = table.clone(pose)
        camera.shown = first
        return first
    end
    local part = 1 - math.exp(-SMOOTH * dt)
    shown.x += (pose.x - shown.x) * part
    shown.y += (pose.y - shown.y) * part
    shown.z += (pose.z - shown.z) * part
    shown.fov += (pose.fov - shown.fov) * part
    shown.pitch += wrap(pose.pitch - shown.pitch) * part
    shown.roll = wrap(shown.roll + wrap(pose.roll - shown.roll) * part)
    shown.yaw = wrap(shown.yaw + wrap(pose.yaw - shown.yaw) * part)
    return shown
end

-- Pulls the camera in front of anything between it and `focus`. `clear` answers whether a point
-- can be seen from there.
function Camera.pull_in(pose: Pose, focus: Point, clear: (number, number, number) -> boolean): Pose
    for _, part in { 1, 0.75, 0.5, 0.3 } do
        local x = focus.x + (pose.x - focus.x) * part
        local y = focus.y + (pose.y - focus.y) * part
        local z = focus.z + (pose.z - focus.z) * part
        if part == 0.3 or clear(x, y, z) then
            local near = table.clone(pose)
            near.x, near.y, near.z = x, y, z
            return near
        end
    end
    return pose
end

return Camera
