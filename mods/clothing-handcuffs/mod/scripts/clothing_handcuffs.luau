--!strict
-- Clothing & Handcuffs
--
-- Take clothes from adults who can't defend themselves, one piece at a time or all at once.
-- Cuff, walk, carry and free people with handcuffs that police officers may drop.
-- The native plugin (clothing_handcuffs.asi) reads and removes the clothes.

local Actions = require("ch_actions")
local Body = require("ch_body")
local Draw = require("ui_kit_draw")
local Dress = require("ch_dress")
local Game = require("ch_game")
local Look = require("ch_look")
local Mod = require("ch_mod")
local People = require("ch_people")
local Prompts = require("mk_prompts")
local Report = require("ch_report")
local Screen = require("ui_kit_game")
local Settings = require("ch_settings")
local Wardrobe = require("ch_wardrobe")
local WardrobeView = require("ch_wardrobe_view")

local function log(text: string)
    vise.log(string.sub("Clothing: " .. text, 1, 250)) -- a longer line is refused
end

-- The locker works but is parked: the user wants to rethink keeping clothes first.
local KEEP_CLOTHES = false

local settings = Settings.load()
vise.ui.on_menu(function()
    Settings.draw(settings, KEEP_CLOTHES)
end)

local body = Body.new()
local dress = Dress.new()

local function worn(ped: string, reply: any)
    Body.worn(body, ped, reply)
end

local function change(ped: string, off: any, on: any, reply: any)
    Dress.change(dress, ped, off, on, reply)
end

local function add_body(ped: string, reply: any)
    Dress.add_body(dress, ped, reply)
end

-- Other mods, Close Quarters for one, ask for a whole outfit change here.
local look = Look.new({ worn = worn, change = change, add_body = add_body }, Game.person)

local mod = Mod.new({
    game = Game,
    clothes = {
        worn = worn,
        remove = function(ped, garments, reply)
            Body.remove(body, ped, garments, reply)
        end,
        change = change,
        add_body = add_body,
        cancel = function(ped)
            Dress.cancel(dress, ped)
        end,
    },
    backend = {
        get = function(name)
            return vise.gameui.save_get(name)
        end,
        set = function(name, generation, payload)
            return vise.gameui.save_set(name, generation, payload)
        end,
    },
    acts = Actions.cuffs,
    voice = Actions.voice,
    settings = {
        drop_chance = function()
            return settings.drop_chance
        end,
        start_with_cuffs = function()
            return settings.start_with_cuffs
        end,
    },
    keep_clothes = KEEP_CLOTHES,
    log = log,
})

local wardrobe = Wardrobe.new(mod.locker, { worn = worn, change = change, keep = Dress.keep }, log)

local function tick_wardrobe(dt: number)
    local player = Game.player()
    local free = if player and not Game.busy(player) then player else nil
    if settings.open_locker then
        settings.open_locker = false
        if free then
            Wardrobe.open(wardrobe, free)
        end
    end
    if Wardrobe.is_open(wardrobe) then
        Game.pause_all()
        Wardrobe.tick(wardrobe, dt, free, Game.buttons())
    end
end

local report_in = 0

local function tick_report(dt: number)
    report_in -= dt
    local player = Game.player()
    local me = if settings.report and report_in <= 0 and player and mod.settled >= Mod.SETTLE_SECONDS
        then Game.person(player) else nil
    if player == nil or me == nil then
        return
    end
    report_in = Report.SECONDS
    local cuffs = Actions.cuffs
    worn(player, function(pieces: any, why: string?)
        log(Report.player(pieces, why, cuffs.ready(), mod.cuffs.count, cuffs.has(player), cuffs.in_hand(player)))
    end)
    local closest: any = nil
    for _, ped in Game.nearby(player) do
        local person = Game.person(ped)
        if person and (closest == nil or People.distance(me, person) < People.distance(me, closest)) then
            closest = person
        end
    end
    log(if closest then Report.person(me, closest) else "closest: nobody")
end

vise.on_tick(function(dt: number)
    Body.tick(body, dt)
    Dress.tick(dress, dt)
    Look.tick(look)
    tick_wardrobe(dt)
    local showing = Wardrobe.is_open(wardrobe)
    Mod.tick(mod, dt, showing)
    tick_report(dt)

    local width, height = Screen.screen()
    if width and height then
        Draw.set_screen(width, height)
    end
    Draw.begin_frame(dt)
    local view = Mod.view(mod)
    if showing then
        WardrobeView.draw(wardrobe)
    elseif view then
        Prompts.draw(view.rows, view.x, view.y, view.z, mod.carried ~= nil)
    end
    if mod.pair and not showing then
        Prompts.tag("HANDCUFFS", mod.pair.x, mod.pair.y, mod.pair.z)
    end
    if mod.message then
        Prompts.message(mod.message)
    end
    Draw.end_frame()
end)
