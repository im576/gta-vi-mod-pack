--!strict
-- One scene from walking up to walking away. It keeps its own clock: both people start every
-- clip on the same tick, so they stay together. `game` is cq_game, or a fake in the tests.
local Book = require("cq_book")
local Nudge = require("cq_nudge")
local People = require("cq_people")

export type Anchor = { place: string, x: number, y: number, z: number, heading: number }
export type Spot = { x: number, y: number, z: number, heading: number }
export type Playing = {
    rate: number, phase: number, loop: boolean, blend: number, at: Spot?,
}
type Want = { to: number, by: number, left: number, tries: number }
export type Scene = {
    game: any,
    me: string,
    them: string,
    me_male: boolean,
    anchor: Anchor,
    list: { Book.Position },
    at: number,
    first: boolean, -- nothing has played yet
    phase: string, -- walk, load, move, loop, done
    left: number, -- for walking there
    want: Want?, -- the position being loaded
    queue: { Book.Move },
    after: string, -- what follows the queue: loop or done
    move: Book.Move?, -- playing now
    t: number, -- seconds into it, at normal speed
    pace: number,
    frozen: boolean,
    swapped: boolean,
    placed: boolean,
    spread: boolean, -- the game ignored the clips' own spacing
    check_in: number?,
    nudge: Nudge.Nudge,
    nudge_for: (key: string) -> Nudge.Nudge,
    dirty: boolean,
    redo_in: number,
    beat: number,
    why: string?, -- why it stopped
    random: () -> number,
    log: (string) -> (),
}

local Scene = {}

Scene.PACES = { 0.6, 0.8, 1, 1.2, 1.4 }
local NORMAL = 3
local WALK_SECONDS, LOAD_SECONDS, LOAD_TRIES = 8, 5, 3
local ARRIVED, TOO_FAR, DRIFTED = 1.4, 4, 6
local FIRST_BLEND, BLEND, STOP_BLEND = 0.6, 0.25, 0.4
local STILL = 0.001 -- a rate of zero would restart the clip's own default
local CHECK_AFTER, TOGETHER = 0.5, 0.05
local REDO = 0.12
local HIPS = 1 -- metres from the floor to a standing person's position

-- Where the second person goes when the clips don't bring their own spacing: ahead, side, turn.
local SPREAD: { [string]: Book.Gap } = {
    stand = { 0.55, 0, 180 }, lean = { 0.5, 0, 180 }, kitchen = { 0.5, 0, 180 }, shower = { 0.45, 0, 180 },
    sit = { 0, 0.55, 0 }, sitlean = { 0, 0.55, 0 }, couch = { 0, 0.55, 0 }, balcony = { 0, 0.5, 0 },
    lying = { 0, 0.35, 0 }, lounging = { 0, 0.35, 0 }, bed = { 0, 0.4, 0 },
}
-- Clips made for a sun lounger, played on something lower or higher.
local LIFT: { [string]: number } = { towel = -0.35, bed = 0.2 }

local function kind(position: Book.Position): string
    return string.match(position.style, "^%a+") or ""
end

function Scene.position(scene: Scene): Book.Position
    return scene.list[scene.at]
end

function Scene.key(scene: Scene): string
    return Nudge.key(Scene.position(scene).style, scene.anchor.place)
end

function Scene.new(o: {
    game: any, me: string, them: string, me_male: boolean, anchor: Anchor, list: { Book.Position }, at: number,
    nudge_for: (key: string) -> Nudge.Nudge, random: () -> number, log: (string) -> (),
}): Scene
    local scene: Scene = {
        game = o.game, me = o.me, them = o.them, me_male = o.me_male, anchor = o.anchor, list = o.list, at = o.at,
        first = true, phase = "walk", left = WALK_SECONDS,
        want = { to = o.at, by = 1, left = LOAD_SECONDS, tries = 0 },
        queue = {}, after = "loop", move = nil, t = 0, pace = NORMAL, frozen = false, swapped = false,
        placed = false, spread = false, check_in = nil, nudge = Nudge.new(), nudge_for = o.nudge_for,
        dirty = false, redo_in = 0, beat = 0, why = nil, random = o.random, log = o.log,
    }
    local mx, my = Nudge.from(o.anchor.x, o.anchor.y, o.anchor.heading, 0.6, -0.4)
    local tx, ty = Nudge.from(o.anchor.x, o.anchor.y, o.anchor.heading, 0.6, 0.4)
    o.game.walk(o.me, mx, my, o.anchor.z + HIPS)
    o.game.walk(o.them, tx, ty, o.anchor.z + HIPS)
    o.game.look(o.them, o.me, WALK_SECONDS * 1000)
    return scene
end

-- Where the first and the second person belong now.
function Scene.spots(scene: Scene, settled: boolean): (Spot, Spot)
    local position, anchor, both, them = Scene.position(scene), scene.anchor, scene.nudge.both, scene.nudge.them
    local lift = if kind(position) == "lying" then LIFT[anchor.place] or 0 else 0
    local x, y = Nudge.from(anchor.x, anchor.y, anchor.heading, both.ahead, both.side)
    local a: Spot = { x = x, y = y, z = anchor.z + both.up + lift, heading = anchor.heading + both.turn }
    local gap = if settled and position.held then position.held else position.gap
    if gap == nil then
        gap = if scene.spread then SPREAD[kind(position)] else nil
    end
    local ahead, side, turn = 0, 0, 0
    if gap then
        ahead, side, turn = gap[1], gap[2], gap[3]
    end
    local bx, by = Nudge.from(a.x, a.y, a.heading, ahead + them.ahead, side + them.side)
    return a, { x = bx, y = by, z = a.z + them.up, heading = a.heading + turn + them.turn }
end

local function rate(scene: Scene): number
    if scene.frozen then
        return STILL
    end
    return if scene.phase == "loop" then Scene.PACES[scene.pace] else 1
end

local function seconds(scene: Scene): number
    local move = scene.move
    return if move then move[3] / 1000 else 1
end

-- Starts the current clip for both, from where the scene's clock is.
local function start(scene: Scene, blend: number)
    local position, move = Scene.position(scene), scene.move :: Book.Move
    local looping = scene.phase == "loop"
    local mine_first = Book.player_first(position, scene.me_male, scene.swapped)
    local first, second = if mine_first then scene.me else scene.them, if mine_first then scene.them else scene.me
    local a, b = Scene.spots(scene, looping)
    local shared = position.gap == nil
    if not shared and not scene.placed then
        scene.game.put(first, a.x, a.y, a.z + HIPS, a.heading)
        scene.game.put(second, b.x, b.y, b.z + HIPS, b.heading)
    end
    scene.placed = true
    local dict = Book.dict(position, move)
    local phase = math.clamp(scene.t / seconds(scene), 0, 0.99)
    for i, ped in { first, second } do
        scene.game.play(ped, dict, move[i], {
            rate = rate(scene), phase = phase, loop = looping, blend = blend,
            at = if shared then (if i == 1 then a else b) else nil,
        } :: Playing)
    end
    if shared and scene.check_in == nil then
        scene.check_in = CHECK_AFTER
    end
end

local function done(scene: Scene, why: string?, blend: number)
    if scene.phase == "done" then
        return
    end
    scene.phase, scene.why, scene.want = "done", why, nil
    scene.game.stop(scene.me, blend)
    scene.game.stop(scene.them, blend)
    scene.game.collide(scene.me, scene.them, true)
end

-- The next clip in the queue, or what comes after it.
local function advance(scene: Scene, blend: number)
    local move = table.remove(scene.queue, 1)
    scene.t = 0
    if move then
        scene.phase, scene.move = "move", move
    elseif scene.after == "loop" then
        scene.phase, scene.move = "loop", Scene.position(scene).loop
    else
        done(scene, nil, STOP_BLEND)
        return
    end
    start(scene, blend)
end

local function begin(scene: Scene, queue: { Book.Move }, after: string)
    scene.queue, scene.after, scene.frozen = table.clone(queue), after, false
    advance(scene, BLEND)
end

local function dicts_ready(scene: Scene, to: number, queue: { Book.Move }): boolean
    local position, ready = scene.list[to], true
    local wanted = { [position.dict] = true }
    for _, move in queue do
        wanted[Book.dict(position, move)] = true
    end
    wanted[Book.dict(position, position.loop)] = true
    for dict in wanted do
        ready = scene.game.load(dict) and ready
    end
    return ready
end

local function change(scene: Scene, dt: number)
    local want = scene.want
    if want == nil then
        return
    end
    local path = Book.path(scene.list, if scene.first then nil else scene.at, want.to)
    if dicts_ready(scene, want.to, path) then
        scene.want = nil
        scene.at = want.to
        scene.nudge = scene.nudge_for(Scene.key(scene))
        scene.placed = false
        scene.queue, scene.after, scene.frozen = table.clone(path), "loop", false
        local blend = if scene.first then FIRST_BLEND else BLEND
        if scene.first then
            scene.game.collide(scene.me, scene.them, false)
        elseif #path == 0 then
            blend = STOP_BLEND
        end
        scene.first = false
        advance(scene, blend)
        return
    end
    want.left -= dt
    if want.left > 0 then
        return
    end
    scene.log("not loaded: " .. scene.list[want.to].dict)
    if want.tries + 1 >= LOAD_TRIES or #scene.list == 1 then
        scene.want = nil
        if scene.first then
            done(scene, "not loaded", 0.2)
        end
    else
        scene.want = { to = Book.step(scene.list, want.to, want.by), by = want.by, left = LOAD_SECONDS, tries = want.tries + 1 }
    end
end

local function away(scene: Scene, person: People.Person): number
    return math.sqrt((person.x - scene.anchor.x) ^ 2 + (person.y - scene.anchor.y) ^ 2)
end

function Scene.stop(scene: Scene, why: string?)
    done(scene, why, BLEND)
end

-- `me` and `them` are how the two are now. The caller has already checked they are all right.
function Scene.tick(scene: Scene, dt: number, me: People.Person, them: People.Person)
    if scene.phase == "done" then
        return
    elseif scene.phase == "walk" then
        scene.left -= dt
        if away(scene, me) <= ARRIVED and away(scene, them) <= ARRIVED then
            scene.phase = "load"
        elseif scene.left <= 0 then
            if math.max(away(scene, me), away(scene, them)) > TOO_FAR then
                done(scene, "couldn't get there", BLEND)
                return
            end
            scene.phase = "load"
        else
            scene.game.load(scene.list[scene.at].dict) -- ready by the time they arrive
            return
        end
    end
    change(scene, dt)
    if scene.phase ~= "move" and scene.phase ~= "loop" then
        return
    end
    if scene.after == "loop" and math.max(away(scene, me), away(scene, them)) > DRIFTED then
        done(scene, "moved away", BLEND)
        return
    end
    scene.t += dt * rate(scene)
    if scene.phase == "loop" then
        scene.t %= seconds(scene)
    elseif scene.t >= seconds(scene) - BLEND then
        advance(scene, BLEND)
        return
    end
    local check = scene.check_in
    if check and check > 0 then
        check -= dt
        scene.check_in = check
        if check <= 0 and Scene.position(scene).gap == nil then
            scene.spread = People.distance(me, them) < TOGETHER
            scene.log("spacing from the clips: " .. (if scene.spread then "no, using the mod's own" else "yes"))
            scene.dirty = scene.dirty or scene.spread
        end
    end
    scene.redo_in -= dt
    if scene.dirty and scene.redo_in <= 0 then
        scene.dirty, scene.redo_in = false, REDO
        scene.placed = false
        start(scene, REDO)
    end
end

-- Playing, and not on the way out.
function Scene.playing(scene: Scene): boolean
    return (scene.phase == "loop" or scene.phase == "move") and scene.after == "loop"
end

function Scene.turn_page(scene: Scene, by: number)
    if Scene.playing(scene) and #scene.list > 1 then
        local from = if scene.want then scene.want.to else scene.at
        scene.want = { to = Book.step(scene.list, from, by), by = by, left = LOAD_SECONDS, tries = 0 }
    end
end

function Scene.set_pace(scene: Scene, by: number): boolean
    local pace = math.clamp(scene.pace + by, 1, #Scene.PACES)
    if not Scene.playing(scene) or pace == scene.pace then
        return false
    end
    scene.pace = pace
    if scene.phase == "loop" and not scene.frozen then
        start(scene, 0.15)
    end
    return true
end

-- One of the position's kisses or small moments, then back to it.
function Scene.react(scene: Scene): boolean
    local beats = Scene.position(scene).beats
    if scene.phase ~= "loop" or scene.want or beats == nil or #beats == 0 then
        return false
    end
    scene.beat = scene.beat % #beats + 1
    begin(scene, { beats[scene.beat] }, "loop")
    return true
end

function Scene.freeze(scene: Scene): boolean
    if Scene.playing(scene) then
        scene.frozen = not scene.frozen
        start(scene, 0.1)
    end
    return scene.frozen
end

function Scene.can_finish(scene: Scene): boolean
    local finish = Scene.position(scene).finish
    return Scene.playing(scene) and finish ~= nil and #finish > 0
end

-- The story's own ending for this place. The scene is over after it.
function Scene.finish(scene: Scene): boolean
    local finish = Scene.position(scene).finish
    if finish == nil or not Scene.can_finish(scene) then
        return false
    end
    scene.want = nil
    begin(scene, { finish[math.min(#finish, math.floor(scene.random() * #finish) + 1)] }, "done")
    return true
end

function Scene.can_swap(scene: Scene): boolean
    return Scene.playing(scene) and Scene.position(scene).roles == "any"
end

function Scene.swap(scene: Scene): boolean
    if not Scene.can_swap(scene) then
        return false
    end
    scene.swapped = not scene.swapped
    scene.placed = false
    start(scene, STOP_BLEND)
    return true
end

-- Gets up the way the clips do it. Asked again on the way out, it ends at once.
function Scene.leave(scene: Scene)
    if not Scene.playing(scene) then
        done(scene, nil, STOP_BLEND)
        return
    end
    local position = Scene.position(scene)
    scene.want = nil
    begin(scene, position.leave or position.quick or {}, "done")
end

function Scene.shift(scene: Scene, who: string, ahead: number, side: number, up: number, turn: number)
    if ahead ~= 0 or side ~= 0 or up ~= 0 or turn ~= 0 then
        Nudge.move(if who == "them" then scene.nudge.them else scene.nudge.both, ahead, side, up, turn)
        scene.dirty = true
    end
end

function Scene.reset_shift(scene: Scene)
    scene.nudge = Nudge.new()
    scene.dirty = true
end

return Scene
