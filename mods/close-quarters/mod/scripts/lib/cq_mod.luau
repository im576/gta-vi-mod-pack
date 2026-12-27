--!strict
-- Decides what the player can do right now and passes it on: talking to a stranger, walking
-- together, starting a scene, or using a camera. Everything outside is passed in.
local Actions = require("cq_actions")
local Book = require("cq_book")
local Company = require("cq_company")
local Hold = require("mk_hold")
local Looks = require("cq_looks")
local People = require("cq_people")
local Play = require("cq_play")
local Rapport = require("cq_rapport")
local Saves = require("cq_saves")
local Scene = require("cq_scene")
local Spots = require("cq_spots")
local Studio = require("cq_studio")
local Voice = require("cq_voice")

export type Settings = {
    instant: () -> boolean, dress: () -> boolean, walls: () -> boolean, hide: () -> boolean, report: () -> boolean,
}
type Target = { ped: string, person: People.Person }
type Offer = { ped: string, person: People.Person, spot: Spots.Spot, call: boolean, list: { Book.Position } }
export type Mod = {
    game: any,
    settings: Settings,
    saves: Saves.Saves,
    looks: Looks.Looks,
    random: () -> number,
    log: (string) -> (),
    rapport: Rapport.Rapport,
    company: Company.Company,
    voice: Voice.Voice,
    actions: Actions.Actions,
    spots: Spots.Spots,
    studio: Studio.Studio,
    settled: number,
    player: string?,
    me: People.Person?,
    health: number,
    hurt_left: number, -- nothing shows for a moment after being hit
    was: { [string]: boolean },
    story: boolean,
    story_in: number,
    interior: number,
    place_in: number,
    target: Target?,
    look_in: number,
    watch_in: number,
    talk: Hold.Hold,
    start: Hold.Hold,
    dress: Hold.Hold,
    menu: { ped: string, items: { Actions.Item }, at: number }?,
    partner: string?,
    partner_near: People.Person?,
    partner_in: number,
    holding: boolean, -- the partner's hand
    offer: Offer?,
    calling: { ped: string, left: number }?,
    play: Play.Play?,
    dress_left: number,
    message: string?,
    message_left: number,
    report_in: number,
}

local Mod = {}

Mod.SETTLE_SECONDS = 10 -- the nearby list isn't safe to read while a save is still loading
local TALK, KEEP_TALKING = 6, 7 -- metres
local SHOVE = 1.8
local TOGETHER, CALL = 3.5, 20
local LOOK_EVERY, PLACE_EVERY, STORY_EVERY, WATCH_EVERY = 0.2, 0.25, 0.5, 0.5
local TOUCH = 0.25
local DRESS_SECONDS = 10
local HURT_SECONDS = 3
local MESSAGE_SECONDS = 3
local CONE = 0.8 -- how squarely the player must face someone when the game doesn't say

function Mod.new(o: {
    game: any, settings: Settings, store: Saves.Store, looks: Looks.Looks, random: () -> number, log: (string) -> (),
}): Mod
    local rapport = Rapport.new()
    local saves = Saves.load(o.store)
    local voice = Voice.new(o.game, o.random, o.log)
    return {
        game = o.game, settings = o.settings, saves = saves, looks = o.looks, random = o.random, log = o.log,
        rapport = rapport, company = Company.new(o.game),
        voice = voice, actions = Actions.new(o.game, rapport, voice, o.random, o.settings.instant),
        spots = Spots.new(),
        studio = Studio.new(o.game, o.settings.walls, function(ped)
            local person = o.game.person(ped)
            if person and Saves.learn_shower(saves, {
                x = person.x, y = person.y, z = person.z, heading = math.deg(math.atan2(-person.fx, person.fy)),
            }) then
                o.log("learned a shower")
            end
        end),
        settled = 0, player = nil, me = nil, health = 0, hurt_left = 0, was = {}, story = true, story_in = 0, interior = 0, place_in = 0,
        target = nil, look_in = 0, watch_in = 0, talk = Hold.new(), start = Hold.new(), dress = Hold.new(), menu = nil,
        partner = nil, partner_near = nil, partner_in = 0, holding = false, offer = nil, calling = nil, play = nil,
        dress_left = 0, message = nil, message_left = 0, report_in = 0,
    }
end

local function say(mod: Mod, text: string)
    mod.message, mod.message_left = text, MESSAGE_SECONDS
end

local function dress_up(mod: Mod, ped: string)
    if Looks.get(mod.looks, ped) ~= "clothed" then
        Looks.set(mod.looks, ped, "clothed", function(ok, why)
            if not ok then
                mod.log("couldn't dress someone: " .. tostring(why))
            end
        end)
    end
end

-- Nobody leaves undressed.
local function release(mod: Mod, player: string, calm: boolean)
    local ped = mod.company.ped
    if ped then
        dress_up(mod, ped)
        Company.drop(mod.company, player, calm)
    end
end

-- Weapon up, running, hurt or wanted: every prompt goes and hands are let go.
local function cancel(mod: Mod, player: string)
    mod.menu, mod.target, mod.offer, mod.calling = nil, nil, nil, nil
    Actions.stop(mod.actions)
    if mod.company.ped and mod.company.kind == "hands" then
        release(mod, player, true)
    end
end

function Mod.stop(mod: Mod, why: string)
    local play, player = mod.play, mod.player
    if play then
        Play.stop(play, why)
        mod.play = nil
    end
    Studio.off(mod.studio, player)
    if player then
        cancel(mod, player)
        release(mod, player, true)
    end
    Spots.clear(mod.spots)
end

-- Strangers ---------------------------------------------------------------------------------

local function can_talk(person: People.Person?): boolean
    return person ~= nil and People.approachable(person)
end

local function in_front(me: People.Person, person: People.Person): number
    local dx, dy = person.x - me.x, person.y - me.y
    local away = math.sqrt(dx * dx + dy * dy)
    return if away < 0.05 then 1 else (dx * me.fx + dy * me.fy) / away
end

-- The person the player's L2 focus is on.
local function find_target(mod: Mod, player: string, me: People.Person)
    local best: Target?, best_score = nil, -math.huge
    for i, near in mod.game.nearby(player, TALK) do
        if i > 8 then
            break
        end
        local person = mod.game.person(near.ped)
        if person and near.ped ~= mod.partner and can_talk(person) then
            local ahead = in_front(me, person)
            local score = if mod.game.focused(near.ped) then 100 elseif ahead >= CONE then ahead * 2 - near.away * 0.2 else nil
            if score and score > best_score and mod.game.sees(player, near.ped) then
                best, best_score = { ped = near.ped, person = person }, score
            end
        end
    end
    mod.target = best
end

-- Whoever is seen cuffed, carried, knocked out or badly hurt won't be interested afterwards
-- either, however they got away.
local function keep_watch(mod: Mod, dt: number, player: string)
    mod.watch_in -= dt
    if mod.watch_in > 0 then
        return
    end
    mod.watch_in = WATCH_EVERY
    for i, near in mod.game.nearby(player, TALK) do
        if i > 8 then
            break
        end
        local person = mod.game.person(near.ped)
        if person and not People.protagonist(person)
            and (person.cuffed or person.carried or person.cold or person.health <= person.max_health * 0.5) then
            Rapport.spoil(mod.rapport, near.ped)
        end
    end
end

local function choose(mod: Mod, player: string, item: Actions.Item, target: Target)
    local ped = target.ped
    if item.id == "let_go" then
        release(mod, player, true)
        Voice.say(mod.voice, "bye", ped, player)
    elseif item.id == "hands" or item.id == "follow" then
        if mod.company.ped and mod.company.ped ~= ped then
            release(mod, player, true)
        end
        Company.take(mod.company, player, ped, item.id :: any)
        Actions.invite(mod.actions, player, ped)
    elseif item.id == "shove" and mod.me and People.distance(mod.me, target.person) > SHOVE then
        say(mod, "Too far away.")
    else
        Actions.start(mod.actions, item, player, ped, People.police(target.person))
    end
end

local function talk(mod: Mod, dt: number, player: string, me: People.Person, buttons: { [string]: boolean })
    local function tapped(name: string): boolean
        return buttons[name] == true and not mod.was[name]
    end
    local menu = mod.menu
    if menu then
        local person = mod.game.person(menu.ped)
        if person == nil or not can_talk(person) or People.distance(me, person) > KEEP_TALKING then
            mod.menu, mod.target = nil, nil
            return
        end
        mod.target = { ped = menu.ped, person = person }
        mod.game.pause("arrows")
        mod.game.pause("cross")
        mod.game.pause("circle")
        mod.game.pause("triangle")
        if tapped("up") then
            menu.at = (menu.at - 2) % #menu.items + 1
        elseif tapped("down") then
            menu.at = menu.at % #menu.items + 1
        elseif tapped("cross") then
            mod.menu = nil
            choose(mod, player, menu.items[menu.at], { ped = menu.ped, person = person })
        elseif tapped("circle") then
            mod.menu = nil
        end
        return
    end
    mod.look_in -= dt
    if not buttons.L2 or Actions.busy(mod.actions) then
        mod.target = nil
    elseif mod.look_in <= 0 then
        mod.look_in = LOOK_EVERY
        find_target(mod, player, me)
    end
    local target = mod.target
    local pressed = Hold.step(mod.talk, dt, if target then target.ped else nil, buttons.triangle == true)
    if target == nil then
        return
    end
    mod.game.pause("triangle")
    local police = People.police(target.person)
    if pressed == "tap" then
        local item = Actions.quick(mod.actions, target.ped, police)
        if item then
            choose(mod, player, item, target)
        end
    elseif pressed == "held" then
        mod.menu = { ped = target.ped, items = Actions.list(mod.actions, target.ped, police, mod.company.ped == target.ped), at = 1 }
    end
end

-- Scenes ------------------------------------------------------------------------------------

local function look_at_partner(mod: Mod, dt: number, player: string, me: People.Person)
    mod.partner_in -= dt
    if mod.partner_in > 0 then
        return
    end
    mod.partner_in = PLACE_EVERY
    local ped = mod.game.partner()
    local person = if ped and ped ~= player then mod.game.person(ped) else nil
    if ped and person and People.protagonist(person) and People.distance(me, person) <= CALL and People.able(person) then
        mod.partner, mod.partner_near = ped, person
        mod.holding = People.distance(me, person) < 1.6 and mod.game.hands_apart(player, ped) < TOUCH
    else
        mod.partner, mod.partner_near, mod.holding = if ped ~= player then ped else nil, nil, false
    end
end

-- Whom a scene could be with now: a hand being held first, then whoever is walking along, then
-- the partner.
local function companion(mod: Mod, them: People.Person?): (string?, People.Person?, boolean)
    local ped = mod.company.ped
    if ped and them and Rapport.stage(mod.rapport, ped) >= Rapport.RECEPTIVE and mod.company.kind == "hands" and mod.company.joined then
        return ped, them, true
    elseif mod.partner_near and mod.holding then
        return mod.partner, mod.partner_near, true
    elseif ped and them and Rapport.stage(mod.rapport, ped) >= Rapport.RECEPTIVE then
        return ped, them, false
    elseif mod.partner_near then
        return mod.partner, mod.partner_near, false
    end
    return nil, nil, false
end

local function find_offer(mod: Mod, dt: number, player: string, me: People.Person, them: People.Person?): Offer?
    local ped, person, hands = companion(mod, them)
    if ped == nil or person == nil or not People.able(person) or not People.able(me) then
        Spots.clear(mod.spots)
        return nil
    end
    Spots.tick(mod.spots, mod.game, dt, player, me, {
        interior = mod.interior, water = mod.game.water(player), showers = mod.saves.showers,
    })
    if not hands and mod.interior == 0 then
        return nil
    end
    local spot = Spots.best(mod.spots, not hands, mod.interior)
    if spot == nil then
        return nil
    end
    local away = People.distance(me, person)
    local call = not hands and away > TOGETHER
    if call and mod.game.interior(ped) ~= mod.interior then
        return nil
    end
    local list = Book.list(spot.place, me.male, person.male)
    if #list == 0 then
        return nil
    end
    local offer: Offer = { ped = ped, person = person, spot = spot, call = call, list = list }
    return offer
end

local function begin(mod: Mod, player: string, me: People.Person, offer: Offer)
    local spot = offer.spot
    mod.offer, mod.menu, mod.target, mod.calling = nil, nil, nil, nil
    Actions.stop(mod.actions)
    if mod.company.ped == offer.ped and mod.company.kind == "hands" then
        mod.game.let_go(offer.ped, player)
    end
    mod.game.calm(offer.ped, true)
    local scene = Scene.new({
        game = mod.game, me = player, them = offer.ped, me_male = me.male,
        anchor = { place = spot.place, x = spot.x, y = spot.y, z = spot.z, heading = spot.heading },
        list = offer.list, at = Book.start(offer.list, mod.saves.favourites, mod.random()),
        nudge_for = function(key)
            return Saves.nudge(mod.saves, key)
        end,
        random = mod.random, log = mod.log,
    })
    mod.play = Play.new({
        game = mod.game, scene = scene, saves = mod.saves, looks = mod.looks, walls = mod.settings.walls,
        hide = mod.settings.hide, me = me, them = offer.person,
        say = function(text)
            say(mod, text)
        end,
    })
    mod.log("scene at " .. spot.place .. " " .. spot.name)
end

local function offer_scene(mod: Mod, dt: number, player: string, me: People.Person, them: People.Person?, buttons: { [string]: boolean })
    local calling = mod.calling
    local offer = if mod.menu or mod.target or Actions.busy(mod.actions) then nil else find_offer(mod, dt, player, me, them)
    mod.offer = offer
    if calling then
        calling.left -= dt
        if calling.left <= 0 or offer == nil or offer.ped ~= calling.ped then
            mod.calling = nil
        elseif not offer.call then
            begin(mod, player, me, offer)
            return
        end
    end
    local key = if offer and not mod.calling then offer.ped .. offer.spot.place .. tostring(offer.call) else nil
    local pressed = Hold.step(mod.start, dt, key, buttons.right == true)
    if offer == nil then
        return
    end
    mod.game.pause("arrows")
    if pressed ~= "held" then
        return
    elseif offer.call then
        mod.calling = { ped = offer.ped, left = 14 }
        mod.game.walk(offer.ped, me.x, me.y, me.z)
        Voice.say(mod.voice, "call", player, offer.ped)
    else
        begin(mod, player, me, offer)
    end
end

local function after_scene(mod: Mod, player: string, scene: Scene.Scene)
    local them = scene.them
    if mod.company.ped == them then
        if scene.why == nil or scene.why == "moved away" or scene.why == "couldn't get there" or scene.why == "not loaded" then
            Company.resume(mod.company, player)
        else
            release(mod, player, scene.why == "story" or scene.why == "wanted")
        end
    elseif them ~= mod.company.ped then
        mod.game.calm(them, false)
    end
    if mod.settings.dress() then
        dress_up(mod, player)
        dress_up(mod, them)
    elseif Looks.get(mod.looks, player) ~= "clothed" or Looks.get(mod.looks, them) ~= "clothed" then
        mod.dress_left = DRESS_SECONDS
    end
end

-- Hold D-pad up: shown for a while after a scene, and at home for as long as it is needed.
local function get_dressed(mod: Mod, dt: number, player: string, buttons: { [string]: boolean })
    mod.dress_left = math.max(0, mod.dress_left - dt)
    for ped in table.clone(mod.looks.on) do
        if mod.game.person(ped) == nil then
            mod.looks.on[ped] = nil
        end
    end
    local undressed = next(mod.looks.on) ~= nil
    local home = mod.interior ~= 0 and mod.spots.homes[mod.interior] == true
    local showing = undressed and mod.menu == nil and not Looks.busy(mod.looks) and (mod.dress_left > 0 or home)
    local pressed = Hold.step(mod.dress, dt, if showing then "dress" else nil, buttons.up == true)
    if showing then
        mod.game.pause("arrows")
        if pressed == "held" then
            for ped in table.clone(mod.looks.on) do
                dress_up(mod, ped)
            end
            mod.dress_left = 0
        end
    end
end

-- Each tick ---------------------------------------------------------------------------------

local function look_around(mod: Mod, dt: number, player: string)
    mod.story_in -= dt
    if mod.story_in <= 0 then
        mod.story_in = STORY_EVERY
        mod.story = mod.game.story()
    end
    mod.place_in -= dt
    if mod.place_in <= 0 then
        mod.place_in = PLACE_EVERY
        mod.interior = mod.game.interior(player)
    end
end

local function report(mod: Mod, dt: number)
    mod.report_in -= dt
    if not mod.settings.report() or mod.report_in > 0 then
        return
    end
    mod.report_in = 5
    local names = {}
    for _, spot in mod.spots.found do
        table.insert(names, string.format("%s %s %.1f m", spot.place, spot.name, spot.away))
    end
    table.sort(names)
    local partner = mod.partner_near
    mod.log(string.format("interior %d, partner %s, hands %s, company %s, places: %s", mod.interior,
        if partner then string.format("%.1f m", People.distance(mod.me :: any, partner)) else "none", tostring(mod.holding),
        if mod.company.ped then mod.company.kind else "none", if #names > 0 then table.concat(names, "; ") else "none"))
end

local function tick_scene(mod: Mod, dt: number, player: string)
    local play = mod.play :: Play.Play
    local scene = play.scene
    if Play.tick(play, dt, mod.game.person(player), mod.game.person(scene.them), mod.story) then
        mod.play = nil
        mod.log("scene over: " .. tostring(scene.why or "left"))
        after_scene(mod, player, scene)
    end
end

function Mod.tick(mod: Mod, dt: number)
    if mod.message_left > 0 then
        mod.message_left -= dt
        if mod.message_left <= 0 then
            mod.message = nil
        end
    end
    local game = mod.game
    local player = game.player()
    if player ~= mod.player then
        Mod.stop(mod, "player changed")
        mod.player, mod.settled, mod.partner = player, 0, nil
        if player == nil then
            table.clear(mod.looks.on) -- a load: these are other people now
        end
    end
    if player == nil then
        return
    end
    mod.settled += dt
    if mod.settled < Mod.SETTLE_SECONDS then
        return
    end
    look_around(mod, dt, player)
    Rapport.tick(mod.rapport, dt)
    Looks.tick(mod.looks, dt)
    if mod.play then
        tick_scene(mod, dt, player)
        return
    end
    local me = game.person(player)
    local buttons, sticks = game.buttons(), game.sticks()
    mod.me = me
    if me == nil or not People.adult(me) or me.dead or mod.story then
        Mod.stop(mod, "not now")
        mod.was, mod.studio.was, mod.health = buttons, buttons, if me then me.health else 0
        return
    end
    local wanted = game.wanted(player)
    if me.health < mod.health - 3 then
        mod.hurt_left = HURT_SECONDS
    end
    mod.hurt_left = math.max(0, mod.hurt_left - dt)
    local hurt = mod.hurt_left > 0
    mod.health = me.health
    Studio.tick(mod.studio, dt, player, me.male, not me.in_vehicle and not wanted and not hurt, mod.interior, buttons, sticks)
    local filming = mod.studio.mode ~= "off"
    local aiming = buttons.L2 and game.armed(player)
    if me.in_vehicle or wanted or hurt or aiming or game.sprinting(player) or filming then
        if filming then
            mod.menu, mod.target, mod.offer, mod.calling = nil, nil, nil, nil -- hands stay for the picture
        else
            cancel(mod, player)
        end
        if me.in_vehicle or wanted then
            release(mod, player, true)
        end
        Company.tick(mod.company, dt, player, me, if mod.company.ped then game.person(mod.company.ped) else nil)
        mod.was = buttons
        return
    end
    Actions.tick(mod.actions, dt, sticks.lx ~= 0 or sticks.ly ~= 0)
    look_at_partner(mod, dt, player, me)
    local with = mod.company.ped
    local them = if with then game.person(with) else nil
    if Company.tick(mod.company, dt, player, me, them) then
        if with and them then
            dress_up(mod, with)
        end
        them = nil
    end
    keep_watch(mod, dt, player)
    talk(mod, dt, player, me, buttons)
    offer_scene(mod, dt, player, me, them, buttons)
    if mod.play == nil then
        get_dressed(mod, dt, player, buttons)
    end
    report(mod, dt)
    mod.was = buttons
end

export type View = {
    x: number?, y: number?, z: number?,
    rows: { any }?, -- at that point
    labels: { string }?, chosen: number?, -- a list beside it instead
    corner: { any }, -- on the right, above the game's own
    message: string?,
}

-- What to draw this tick.
function Mod.view(mod: Mod): View
    local view: View = { corner = {}, message = mod.message }
    if mod.settled < Mod.SETTLE_SECONDS then
        return view
    end
    local play, menu, target, offer = mod.play, mod.menu, mod.target, mod.offer
    if play then
        view.corner = Play.rows(play)
        return view
    end
    view.corner = Studio.rows(mod.studio)
    if mod.studio.mode ~= "off" then
        return view
    elseif target then
        if menu then
            view.x, view.y, view.z = target.person.x, target.person.y, target.person.z + 0.35
            view.labels, view.chosen = {}, menu.at
            for _, item in menu.items do
                table.insert(view.labels :: { string }, item.label)
            end
            table.insert(view.corner, { button = "circle", label = "CLOSE" })
            return view
        end
        local quick = Actions.quick(mod.actions, target.ped, People.police(target.person))
        if quick then
            table.insert(view.corner, { button = "triangle", label = if quick.flirt and quick.stage == 0 then "FLIRT" else quick.label })
        end
        table.insert(view.corner, { button = "triangle", label = "ACTIONS", ring = Hold.progress(mod.talk) })
    elseif offer and not mod.calling then
        view.x, view.y, view.z = offer.spot.x, offer.spot.y, offer.spot.z + offer.spot.top
        view.rows = { { button = "right", label = if offer.call then "CALL OVER" else "START SCENE", ring = Hold.progress(mod.start) } }
    end
    if mod.dress.key ~= nil then
        table.insert(view.corner, { button = "up", label = "GET DRESSED", ring = Hold.progress(mod.dress) })
    end
    return view
end

return Mod
