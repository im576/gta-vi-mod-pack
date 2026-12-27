--!strict
-- What the player can do with a stranger, who takes it well and how they answer. Nothing here
-- works on someone who said no for good. `game` is cq_game, or a fake in the tests.
local People = require("cq_people")
local Rapport = require("cq_rapport")
local Voice = require("cq_voice")

export type Item = { id: string, label: string, stage: number, flirt: number?, rude: boolean?, alone: boolean?, with: boolean? }
-- `ped` with `by`: it also waits for them to finish talking, until then at the latest.
type Step = { at: number, run: () -> (), ped: string?, by: number? }
export type Actions = {
    game: any,
    rapport: Rapport.Rapport,
    voice: Voice.Voice,
    random: () -> number,
    always: () -> boolean, -- Instant Rapport
    steps: { Step },
    clock: number,
    busy_with: string?,
    pair: { a: string, b: string, left: number }?, -- a hug or a kiss under way
}

local Actions = {}

-- `flirt` is how often it goes down well. `alone` needs them not to be with the player yet,
-- `with` needs them to be.
Actions.ITEMS = {
    { id = "compliment", label = "COMPLIMENT", stage = 0, flirt = 0.6 },
    { id = "check_out", label = "CHECK OUT", stage = 0, flirt = 0.45 },
    { id = "tease", label = "TEASE", stage = 1, flirt = 0.55 },
    { id = "close", label = "PULL CLOSE", stage = 2 },
    { id = "hands", label = "HOLD HANDS", stage = 2 },
    { id = "follow", label = "FOLLOW ME", stage = 2 },
    { id = "pose", label = "STRIKE A POSE", stage = 0 },
    { id = "trash", label = "TRASH TALK", stage = 0, rude = true, alone = true },
    { id = "shove", label = "SHOULDER CHECK", stage = 0, rude = true, alone = true },
    { id = "let_go", label = "LET GO", stage = 0, with = true },
} :: { Item }

local LISTEN, LISTEN_MOST = 1.6, 5 -- seconds before an answer

type Gesture = { string }
local THUMB: Gesture = { "0x2534f4cb", "0x8c471d5b" }
local WAVE: Gesture = { "0x6f5ae843", "0xcd852836" }
local GREET: Gesture = { "0x0121b1a3", "0x2446f1b3" }
local DISMISS: Gesture = { "0x0121b1a3", "0x678ca090" }
local STARE: Gesture = { "0x2534f4cb", "0x1007524d" }
local FLIP: Gesture = { "0x65d46c10", "0xaaa8d181" }
local FLEX: { Gesture } = { { "0x51cce27b", "0x008efd09" }, { "0x51cce27b", "0x4f479051" }, { "0x13dbdfb6", "0xe2e47ff9" } }

-- The game's own couple goodbyes, with the spacing ViceNET (MIT) measured: metres ahead and to
-- the side, degrees turned. The player's clip comes first.
local EMBRACES = {
    {
        dict = "scripted@non_interactive_events@interaction@close_goodbye@warm-embrace@generic@stand@1m_1f",
        mine = "action_ped_01", theirs = "action_ped_00", ahead = 0.51, side = 0.06, seconds = 7.9,
    },
    {
        dict = "scripted@non_interactive_events@interaction@prototype@close_goodbye@kiss-cheek@stand@1m_1f",
        mine = "action_ped_01", theirs = "action_ped_00", ahead = 0.8, side = 0.06, seconds = 6,
    },
}

function Actions.new(
    game: any, rapport: Rapport.Rapport, voice: Voice.Voice, random: () -> number, always: () -> boolean
): Actions
    return {
        game = game, rapport = rapport, voice = voice, random = random, always = always,
        steps = {}, clock = 0, busy_with = nil, pair = nil,
    }
end

-- What the list offers for this person. The police only take a compliment.
function Actions.list(actions: Actions, ped: string, police: boolean, with: boolean): { Item }
    if police then
        return { Actions.ITEMS[1] }
    end
    local stage, over = Rapport.stage(actions.rapport, ped), Rapport.over(actions.rapport, ped)
    local list: { Item } = {}
    for _, item in Actions.ITEMS do
        local fits = item.stage <= stage and not (item.alone and with) and (with or not item.with)
        if over and not item.rude and item.id ~= "pose" and item.id ~= "let_go" then
            fits = false
        end
        if fits then
            table.insert(list, item)
        end
    end
    return list
end

-- What a tap of the button does: the next friendly thing to try.
function Actions.quick(actions: Actions, ped: string, police: boolean): Item?
    if police then
        return Actions.ITEMS[1]
    elseif Rapport.over(actions.rapport, ped) then
        return nil
    end
    local stage = Rapport.stage(actions.rapport, ped)
    local id = if stage >= Rapport.RECEPTIVE then "close" elseif stage == Rapport.FRIENDLY then "tease" else "compliment"
    for _, item in Actions.ITEMS do
        if item.id == id then
            return item
        end
    end
    return nil
end

local function after(actions: Actions, seconds: number, run: () -> ())
    table.insert(actions.steps, { at = actions.clock + seconds, run = run })
end

-- Their answer: once the player has finished talking, if they are still in a state to give one.
local function answer(actions: Actions, player: string, ped: string, run: () -> ())
    table.insert(actions.steps, { at = actions.clock + LISTEN, ped = player, by = actions.clock + LISTEN_MOST, run = function()
        local person = actions.game.person(ped)
        if person and People.able(person) then
            run()
        elseif actions.busy_with == ped then
            actions.busy_with = nil
        end
    end })
end

local function gesture(actions: Actions, ped: string, clip: Gesture)
    actions.game.load(clip[1])
    actions.game.play(ped, clip[1], clip[2], { upper = true, blend = 0.2 })
end

function Actions.busy(actions: Actions): boolean
    return actions.busy_with ~= nil
end

local function finish(actions: Actions, ped: string)
    after(actions, 1.4, function()
        actions.busy_with = nil
    end)
    actions.game.stand(ped, 2500)
end

local function flirt(actions: Actions, item: Item, player: string, ped: string, police: boolean)
    gesture(actions, player, if item.id == "check_out" then WAVE else THUMB)
    Voice.say(actions.voice, item.id, player, ped)
    answer(actions, player, ped, function()
        if police then
            Voice.say(actions.voice, "police", ped, player)
            finish(actions, ped)
            return
        end
        local chance = if actions.always() then 1 else item.flirt :: number
        local reply = Rapport.ask(actions.rapport, ped, chance, actions.random())
        if reply == "yes" then
            gesture(actions, ped, GREET)
            local keen = Rapport.stage(actions.rapport, ped) >= Rapport.RECEPTIVE
            Voice.say(actions.voice, if keen then "receptive" else "yes", ped, player)
        elseif reply == "no" then
            Voice.say(actions.voice, "no", ped, player)
        elseif reply == "over" then
            gesture(actions, ped, DISMISS)
            Voice.say(actions.voice, "over", ped, player)
        end
        finish(actions, ped)
    end)
end

local function rude(actions: Actions, item: Item, player: string, ped: string)
    Rapport.spoil(actions.rapport, ped)
    if item.id == "trash" then
        gesture(actions, player, STARE)
        Voice.say(actions.voice, "trash", player, ped)
        answer(actions, player, ped, function()
            gesture(actions, ped, FLIP)
            Voice.say(actions.voice, "angry", ped, player)
            if actions.random() < 0.15 then
                actions.game.fight(ped, player)
            end
            actions.busy_with = nil
        end)
        return
    end
    actions.game.flinch(ped, player)
    after(actions, 0.9, function()
        local person = actions.game.person(ped)
        if person and not (person.dead or person.cold) then
            Voice.say(actions.voice, "shoved", ped, player)
        end
        if actions.random() < 0.3 then
            actions.game.fight(ped, player)
        else
            actions.game.flee(ped, player)
        end
        actions.busy_with = nil
    end)
end

local function embrace(actions: Actions, player: string, ped: string)
    local how = EMBRACES[math.min(#EMBRACES, math.floor(actions.random() * #EMBRACES) + 1)]
    actions.game.load(how.dict)
    after(actions, 0.9, function()
        if not actions.game.load(how.dict) or not actions.game.beside(ped, player, how.ahead, how.side, 180) then
            actions.busy_with = nil
            return
        end
        actions.game.collide(player, ped, false)
        actions.game.play(player, how.dict, how.mine, { blend = 0.3 })
        actions.game.play(ped, how.dict, how.theirs, { blend = 0.3 })
        actions.pair = { a = player, b = ped, left = how.seconds }
    end)
end

-- Does one thing from the list. "hands", "follow" and "let_go" are the caller's to carry out.
function Actions.start(actions: Actions, item: Item, player: string, ped: string, police: boolean)
    if actions.busy_with or item.id == "hands" or item.id == "follow" or item.id == "let_go" then
        return
    end
    actions.busy_with = ped
    actions.game.face(player, ped, 900)
    if item.id ~= "shove" then
        actions.game.face(ped, player, 900)
        actions.game.look(ped, player, 3000)
    end
    after(actions, if item.id == "shove" then 0.2 else 0.5, function()
        if item.flirt then
            flirt(actions, item, player, ped, police)
        elseif item.rude then
            rude(actions, item, player, ped)
        elseif item.id == "close" then
            embrace(actions, player, ped)
        else
            gesture(actions, player, FLEX[math.min(#FLEX, math.floor(actions.random() * #FLEX) + 1)])
            after(actions, 2, function()
                Voice.say(actions.voice, "pose", ped, player)
                actions.busy_with = nil
            end)
        end
    end)
end

-- "Come with me", and a yes. Nobody waits for it: they are already on their way.
function Actions.invite(actions: Actions, player: string, ped: string)
    Voice.say(actions.voice, "invite", player, ped)
    answer(actions, player, ped, function()
        Voice.say(actions.voice, "agree", ped, player)
    end)
end

-- Ends a hug, and forgets anything that hadn't happened yet.
function Actions.stop(actions: Actions)
    local pair = actions.pair
    actions.pair = nil
    actions.steps = {}
    actions.busy_with = nil
    if pair then
        actions.game.stop(pair.a, 0.3)
        actions.game.stop(pair.b, 0.3)
        actions.game.collide(pair.a, pair.b, true)
    end
end

function Actions.tick(actions: Actions, dt: number, moved: boolean)
    actions.clock += dt
    local due: { Step } = {}
    for i = #actions.steps, 1, -1 do
        local step = actions.steps[i]
        local talking = step.ped ~= nil and actions.clock < (step.by or 0) and actions.game.speaking(step.ped)
        if step.at <= actions.clock and not talking then
            table.insert(due, 1, table.remove(actions.steps, i) :: Step)
        end
    end
    for _, step in due do
        step.run()
    end
    local pair = actions.pair
    if pair then
        pair.left -= dt
        if pair.left <= 0 or moved then
            Actions.stop(actions)
        end
    end
end

return Actions
