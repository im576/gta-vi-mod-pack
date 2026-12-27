--!strict
-- Picks the person the player is dealing with, runs the prompts beside them and sends each
-- choice to the part that does it: ch_taking for clothes, ch_cuffs for handcuffs.
-- The game, plugin and save are passed in.
local Cuffs = require("ch_cuffs")
local Drops = require("ch_drops")
local Flow = require("ch_flow")
local Garments = require("ch_garments")
local Hold = require("mk_hold")
local Locker = require("ch_locker")
local People = require("ch_people")
local Reactions = require("ch_reactions")
local Taking = require("ch_taking")

export type Pause = "arrows" | "back" | "cuff" | "walk" | "carry"
export type Game = {
    player: () -> string?,
    busy: (player: string) -> boolean, -- aiming, driving or dead: no prompts
    nearby: (player: string) -> { string },
    around: (player: string) -> { string }, -- people who are down, farther out
    person: (ped: string) -> People.Person?,
    carried: (player: string) -> string?,
    buttons: () -> Flow.Buttons,
    pause: (which: Pause) -> (), -- the game ignores these buttons this tick
    punch: () -> (), -- the tap on Square or X that Cuff held back
}
export type Settings = { drop_chance: () -> number, start_with_cuffs: () -> boolean }
export type Parts = {
    game: Game,
    clothes: Taking.Clothes & { cancel: (ped: string) -> () },
    backend: Locker.Backend,
    acts: Cuffs.Acts,
    voice: Reactions.Voice,
    settings: Settings,
    keep_clothes: boolean, -- taken clothes go to the locker; otherwise they are just gone
    log: (string) -> (),
}
export type View = { x: number, y: number, z: number, rows: { Flow.Row } }
type Target = { ped: string, id: string, person: People.Person }
export type Mod = {
    game: Game,
    parts: Parts,
    locker: Locker.Locker,
    taking: Taking.Taking,
    cuffs: Cuffs.Cuffs,
    reactions: Reactions.Reactions,
    drops: Drops.Drops,
    log: (string) -> (),
    flow: Flow.Flow,
    strip: Hold.Hold,
    cuff: Hold.Hold,
    walk: Hold.Hold,
    now: number,
    player: string?,
    settled: number,
    scan_in: number,
    around_in: number,
    read_in: number,
    story_in: number,
    target: Target?,
    carried: string?,
    slept: string?, -- the carried person was unconscious during this carry
    awake_for: number,
    armed: boolean, -- handcuffs in hand
    pair: Drops.Spot?, -- handcuffs on the ground to label
    list: { Garments.Garment },
    slots: Garments.Slots,
    build: { [string]: number }, -- people whose body must be built again, and in how long
    bodied: { [string]: boolean },
    taken: { [string]: { [string]: boolean } },
    taken_order: { string },
    generation: number?,
    message: string?,
    message_left: number,
    said: { [string]: boolean },
}

local Mod = {}

Mod.SETTLE_SECONDS = 10 -- the nearby list isn't safe to read while a save is still loading
Mod.REACH = 2.2 -- metres
Mod.KEEP_REACH = 2.7
local SCAN_SECONDS = 0.25
local READ_SECONDS = 1
local BUILD_SECONDS = 0.6
local MESSAGE_SECONDS = 3
local REMEMBERED_PEOPLE = 64

local function say(mod: Mod, text: string)
    mod.message = text
    mod.message_left = MESSAGE_SECONDS
end

local function log_once(mod: Mod, text: string)
    if not mod.said[text] then
        mod.said[text] = true
        mod.log(text)
    end
end

local function see(mod: Mod, ped: string): People.Person?
    local person = mod.game.person(ped)
    if person then
        person.carried = ped == mod.carried
        if mod.cuffs.out[ped .. person.model] then
            person.mission = false -- cuffing or lifting someone may make the game count them as that
        end
    end
    return person
end

local function react(mod: Mod, kind: Reactions.Kind, ped: string)
    local person = see(mod, ped)
    if person and People.adult(person) and People.awake(person) then
        Reactions.react(mod.reactions, kind, ped)
    end
end

local function on_cuffs(mod: Mod, event: Cuffs.Event, ped: string)
    if event == "cuffed" then
        say(mod, "Handcuffs left: " .. mod.cuffs.count)
        react(mod, "cuffed", ped)
    elseif event == "lifted" then
        react(mod, "lifted", ped)
    elseif event == "cuff_failed" then
        say(mod, "Couldn’t cuff them.")
    elseif event == "uncuff_failed" then
        say(mod, "Couldn’t take the cuffs off.")
    elseif event == "lift_failed" then
        say(mod, "Couldn’t pick them up.")
    elseif event == "no_room" then
        say(mod, "No room for the handcuffs. Free your melee slot.")
    elseif event == "dropped" then
        local person = see(mod, ped)
        if person then
            Drops.leave(mod.drops, person)
        end
    end
    mod.log("handcuffs: " .. event)
end

function Mod.new(parts: Parts): Mod
    local locker = Locker.new(parts.backend)
    local mod: Mod
    mod = {
        game = parts.game,
        parts = parts,
        locker = locker,
        taking = Taking.new(parts.clothes, if parts.keep_clothes then locker else nil, function(ped)
            return parts.game.person(ped) ~= nil
        end, parts.log),
        cuffs = Cuffs.new(parts.acts, parts.backend, function(ped)
            return see(mod, ped)
        end, function(event, ped)
            on_cuffs(mod, event, ped)
        end, parts.log),
        reactions = Reactions.new(parts.voice),
        drops = Drops.new(parts.settings.drop_chance),
        log = parts.log,
        flow = Flow.new(),
        strip = Hold.new(),
        cuff = Hold.new(),
        walk = Hold.new(),
        now = 0,
        player = nil,
        settled = 0,
        scan_in = 0,
        around_in = 0,
        read_in = 0,
        story_in = 0,
        target = nil,
        carried = nil,
        slept = nil,
        awake_for = 0,
        armed = false,
        pair = nil,
        list = {},
        slots = {},
        build = {},
        bodied = {},
        taken = {},
        taken_order = {},
        generation = nil,
        message = nil,
        message_left = 0,
        said = {},
    }
    return mod
end

local function offers(mod: Mod, me: People.Person, person: People.Person): boolean
    return People.defenceless(person) or (mod.armed and People.can_cuff(me, person))
end

local function look(mod: Mod, me: People.Person, ped: string, reach: number): (Target?, number)
    local person = see(mod, ped)
    if person == nil or not offers(mod, me, person) then
        return nil, math.huge
    end
    local away = People.distance(me, person)
    if away > reach then
        return nil, math.huge
    end
    return { ped = ped, id = ped .. person.model, person = person }, away
end

local function set_target(mod: Mod, target: Target?)
    local old = mod.target
    if (old and old.id) ~= (target and target.id) then
        mod.list, mod.slots, mod.read_in = {}, {}, 0
    end
    mod.target = target
end

-- The person on the player's shoulder, then the one being walked, then whoever is closest.
-- Stays with the current person while they are in reach, unless someone else is clearly closer.
local function find_target(mod: Mod, player: string, me: People.Person)
    if mod.carried then
        set_target(mod, (look(mod, me, mod.carried, math.huge)))
        return
    end
    local walk = mod.cuffs.walk
    if walk then
        set_target(mod, (look(mod, me, walk.ped, Cuffs.FOLLOW_REACH)))
        return
    end
    local best: Target?, best_away = nil, math.huge
    local current = mod.target
    if current then
        best, best_away = look(mod, me, current.ped, Mod.KEEP_REACH)
        best_away -= 0.5
    end
    if mod.scan_in <= 0 then
        mod.scan_in = SCAN_SECONDS
        for _, ped in mod.game.nearby(player) do
            if ped ~= player and (current == nil or ped ~= current.ped) then
                local target, away = look(mod, me, ped, Mod.REACH)
                if target and away < best_away then
                    best, best_away = target, away
                end
            end
        end
    end
    set_target(mod, best)
end

local function remember(mod: Mod, id: string, garments: { Garments.Garment })
    local taken = mod.taken[id]
    if taken == nil then
        taken = {}
        mod.taken[id] = taken
        table.insert(mod.taken_order, id)
        if #mod.taken_order > REMEMBERED_PEOPLE then
            local oldest = table.remove(mod.taken_order, 1) :: string
            mod.taken[oldest], mod.bodied[oldest] = nil, nil
        end
    end
    for _, garment in garments do
        (taken :: { [string]: boolean })[garment.id] = true
    end
end

local function show_worn(mod: Mod, target: Target, pieces: { Garments.Piece })
    if not Garments.has_body(pieces) and not mod.bodied[target.id] then
        mod.bodied[target.id] = true
        mod.parts.clothes.add_body(target.ped, function(ok, why)
            mod.read_in = 0
            if not ok then
                log_once(mod, "no body to add, so accessories only: " .. tostring(why))
            end
        end)
    end
    local taken = mod.taken[target.id]
    local list: { Garments.Garment }, again: { Garments.Garment } = {}, {}
    for _, garment in Garments.list(pieces) do
        table.insert(if taken and taken[garment.id] then again else list, garment)
    end
    if #again > 0 then
        -- The game dressed them again: these are in the locker already, so just take them off.
        mod.parts.clothes.remove(target.ped, again, function() end)
    end
    mod.list = list
    mod.slots = Garments.assign(list, mod.slots)
end

local function read_worn(mod: Mod)
    local target = mod.target
    if target == nil or mod.read_in > 0 or Taking.busy(mod.taking) or not People.defenceless(target.person) then
        return
    end
    mod.read_in = READ_SECONDS
    mod.parts.clothes.worn(target.ped, function(pieces, why)
        local now_target = mod.target
        if now_target == nil or now_target.id ~= target.id or Taking.busy(mod.taking) then
            return
        elseif pieces then
            show_worn(mod, target, pieces)
        else
            mod.list, mod.slots = {}, {}
            log_once(mod, "can't read clothes: " .. tostring(why))
        end
    end)
end

local function take(mod: Mod, garments: { Garments.Garment }, kind: Reactions.Kind)
    local target = mod.target
    if target == nil or Taking.busy(mod.taking) then
        return
    end
    if mod.build[target.ped] then
        mod.parts.clothes.cancel(target.ped) -- an older look must not land on top of this
    end
    Taking.start(mod.taking, target.ped, garments, function(result, taken)
        mod.read_in = 0
        if result == "taken" then
            remember(mod, target.id, taken)
            mod.build[target.ped] = BUILD_SECONDS
            local kept = mod.parts.keep_clothes
            say(mod, Garments.taken_text(taken, kept))
            if kept then
                mod.log("locker: " .. Locker.describe(mod.locker))
            end
            react(mod, kind, target.ped)
        elseif result == "unsaved" then
            say(mod, "Couldn’t save clothing.")
        elseif result == "stayed" then
            say(mod, "Couldn’t take that.")
        end
    end)
end

-- Builds a person's body again shortly after the last piece came off, so nothing that the
-- clothes were hiding stays missing.
local function tick_builds(mod: Mod, dt: number)
    if Taking.busy(mod.taking) then
        return
    end
    for ped, left in table.clone(mod.build) do
        if left == math.huge then
            continue -- on its way
        elseif left > dt then
            mod.build[ped] = left - dt
            continue
        end
        mod.build[ped] = math.huge
        mod.parts.clothes.change(ped, {}, {}, function(ok, why)
            if mod.build[ped] == math.huge then
                mod.build[ped] = nil
            end
            if not ok then
                log_once(mod, "couldn't build the body again: " .. tostring(why))
            end
        end)
    end
end

-- Asks for what the mod saved from the very first tick: the game only reads it from a story save
-- when it was asked for before that load. When a load happens, the last story's people and
-- half-finished transfer have nothing to do with this one.
local function watch_story(mod: Mod)
    Cuffs.watch(mod.cuffs)
    local generation, why = Locker.generation(mod.locker)
    if generation == nil then
        log_once(mod, "locker unavailable: " .. tostring(why))
        return
    end
    if generation ~= mod.generation then
        mod.generation = generation
        mod.taken, mod.taken_order, mod.bodied, mod.build = {}, {}, {}, {}
        Taking.reset(mod.taking)
        Drops.reset(mod.drops)
        set_target(mod, nil)
        mod.settled = 0
        if mod.parts.keep_clothes then
            mod.log("locker: " .. Locker.describe(mod.locker))
        end
    end
end

local function watch_carry(mod: Mod, dt: number, player: string)
    local before = mod.carried
    mod.carried = mod.game.carried(player)
    local ped = mod.carried
    if ped ~= before then
        mod.slept, mod.awake_for = nil, 0
        if before then
            Cuffs.landed(mod.cuffs, before)
        end
    end
    local person = if ped then see(mod, ped) else nil
    if ped == nil or person == nil or not People.adult(person) then
        return
    elseif person.out_cold then
        mod.slept, mod.awake_for = ped, 0
    elseif mod.slept == ped and not person.dead and not person.cuffed then
        -- Woke up on the shoulder without cuffs.
        mod.awake_for += dt
        if mod.awake_for > 0.5 then
            mod.slept = nil
            mod.parts.acts.put_down(player, ped)
        end
    end
end

local function watch_ground(mod: Mod, dt: number, player: string, me: People.Person)
    mod.around_in -= dt
    if mod.around_in <= 0 then
        mod.around_in = SCAN_SECONDS
        for _, ped in mod.game.around(player) do
            local person = see(mod, ped)
            if person and Drops.see(mod.drops, ped .. person.model, ped, person) then
                mod.log("an officer dropped handcuffs")
            end
        end
        Drops.follow(mod.drops, mod.game.person)
    end
    if mod.cuffs.synced then
        local found = Drops.tick(mod.drops, dt, me, Cuffs.has_room(mod.cuffs))
        if found == "taken" then
            Cuffs.receive(mod.cuffs)
            say(mod, string.format("Handcuffs picked up: %d of %d", mod.cuffs.count, Cuffs.MOST))
        elseif found == "full" then
            say(mod, string.format("You can only carry %d handcuffs.", Cuffs.MOST))
        end
        mod.pair = Drops.closest(mod.drops, me)
    end
end

-- Which prompt each held button belongs to right now, or nil while it isn't showing.
local function strip_key(mod: Mod): string?
    local target = mod.target
    return if target and #mod.list > 0 and not Taking.busy(mod.taking) then target.id else nil
end

local function cuff_key(mod: Mod, me: People.Person): string?
    local target = mod.target
    if target == nil or mod.flow.open or Cuffs.busy(mod.cuffs) or mod.carried then
        return nil
    elseif People.can_uncuff(target.person) then
        return "uncuff " .. target.id
    end
    return if mod.armed and People.can_cuff(me, target.person) then "cuff " .. target.id else nil
end

local function walk_key(mod: Mod): string?
    local target = mod.target
    if target == nil or mod.flow.open or Cuffs.busy(mod.cuffs) or mod.carried then
        return nil
    end
    return if People.can_walk(target.person) then target.id else nil
end

local function press_buttons(mod: Mod, dt: number, me: People.Person?)
    local buttons = mod.game.buttons()
    local target = mod.target
    local was_open = mod.flow.open
    local action = Flow.step(mod.flow, mod.now, if target then target.id else nil, mod.slots, buttons)
    if Flow.owns_buttons(mod.flow) then
        mod.game.pause("arrows")
        mod.game.pause("back")
        if mod.carried then
            mod.game.pause("carry") -- Throw and Drop come back with Back
        end
    end
    if action and action.kind == "take" and action.garment then
        take(mod, { action.garment }, "taken")
    end

    if Hold.step(mod.strip, dt, strip_key(mod), buttons.back == true) == "held" then
        local all = mod.list
        Flow.close(mod.flow)
        take(mod, all, "stripped")
    end
    if Hold.is_holding(mod.strip) then
        mod.game.pause("back")
    end

    local cuff = if me then cuff_key(mod, me) else nil
    local pressed = Hold.step(mod.cuff, dt, cuff, buttons.cuff == true)
    if cuff then
        mod.game.pause("cuff")
    end
    if pressed == "tap" then
        mod.game.punch()
    elseif pressed == "held" and target then
        if People.can_uncuff(target.person) then
            Cuffs.take_off(mod.cuffs, target.id, target.ped)
        else
            Cuffs.put_on(mod.cuffs, target.id, target.ped)
        end
    end

    local walk = walk_key(mod)
    pressed = Hold.step(mod.walk, dt, walk, buttons.walk == true)
    if walk then
        mod.game.pause("walk")
    end
    if pressed == "tap" and target then
        Cuffs.toggle_walk(mod.cuffs, target.id, target.ped)
    elseif pressed == "held" and target then
        Cuffs.lift(mod.cuffs, target.id, target.ped)
    end
    if was_open ~= mod.flow.open then
        Hold.drop(mod.cuff)
        Hold.drop(mod.walk)
    end
end

-- `hidden` while another screen has the controller, such as the locker.
function Mod.tick(mod: Mod, dt: number, hidden: boolean?)
    mod.now += dt
    mod.scan_in -= dt
    mod.read_in -= dt
    mod.message_left -= dt
    if mod.message_left <= 0 then
        mod.message = nil
    end

    mod.story_in -= dt
    if mod.story_in <= 0 then
        mod.story_in = SCAN_SECONDS
        watch_story(mod)
    end
    Taking.tick(mod.taking, dt)
    tick_builds(mod, dt)
    Reactions.tick(mod.reactions, dt)

    local player = mod.game.player()
    if player ~= mod.player then
        mod.player = player
        mod.settled = 0
    end
    mod.settled += dt
    local me = if player and mod.settled >= Mod.SETTLE_SECONDS then mod.game.person(player) else nil
    mod.pair = nil
    if player and me then
        watch_carry(mod, dt, player)
        Cuffs.tick(mod.cuffs, dt, player, me, mod.carried)
        watch_ground(mod, dt, player, me)
        if mod.parts.settings.start_with_cuffs() and mod.cuffs.synced and mod.cuffs.count == 0
            and next(mod.cuffs.out) == nil and mod.pair == nil then
            Cuffs.receive(mod.cuffs)
        end
        mod.armed = Cuffs.in_hand(mod.cuffs, player)
    end
    if player and me and not hidden and not mod.game.busy(player) then
        find_target(mod, player, me)
        read_worn(mod)
        press_buttons(mod, dt, me)
    else
        set_target(mod, nil)
        press_buttons(mod, dt, nil)
    end
end

local function clothing_rows(mod: Mod, rows: { Flow.Row })
    if #mod.list == 0 then
        return
    end
    if mod.flow.open then
        for _, arrow in Garments.ARROWS do
            local garment = mod.slots[arrow]
            if garment then
                table.insert(rows, { button = arrow, label = garment.label })
            end
        end
    else
        table.insert(rows, { button = "right", label = "CLOTHING" })
    end
    table.insert(rows, { button = "back", label = "STRIP ALL", ring = Hold.progress(mod.strip) })
    if mod.flow.open then
        table.insert(rows, { button = "back", label = "BACK" })
    end
end

-- What to draw, or nil when no prompt shows.
function Mod.view(mod: Mod): View?
    local target = mod.target
    if target == nil then
        return nil
    end
    local rows: { Flow.Row } = {}
    if mod.walk.key and not mod.flow.open then
        table.insert(rows, { button = "walk", label = if mod.cuffs.walk then "STOP" else "WALK" })
        table.insert(rows, { button = "walk", label = "PICK UP", ring = Hold.progress(mod.walk) })
    end
    clothing_rows(mod, rows)
    if mod.cuff.key and not mod.flow.open then
        local label = if People.can_uncuff(target.person) then "UNCUFF" else "CUFF"
        table.insert(rows, { button = "cuff", label = label, ring = Hold.progress(mod.cuff) })
    end
    if #rows == 0 then
        return nil
    end
    local p = target.person
    return { x = p.x, y = p.y, z = p.z, rows = rows }
end

return Mod
