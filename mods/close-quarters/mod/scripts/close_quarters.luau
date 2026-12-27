--!strict
-- Close Quarters
--
-- Scenes between consenting adults made from the game's own animations, free cameras where the
-- game locks its own, and more ways to talk to people on the street.

local Draw = require("ui_kit_draw")
local Game = require("cq_game")
local Looks = require("cq_looks")
local Mod = require("cq_mod")
local Prompts = require("mk_prompts")
local Screen = require("ui_kit_game")
local Settings = require("cq_settings")

local function log(text: string)
    vise.log(string.sub("Close Quarters: " .. text, 1, 250)) -- a longer line is refused
end

local settings = Settings.load()
vise.ui.on_menu(function()
    Settings.draw(settings)
end)

local mod = Mod.new({
    game = Game,
    looks = Looks.new(),
    store = { get = vise.storage.get, set = vise.storage.set },
    random = math.random,
    settings = {
        instant = function()
            return settings.instant
        end,
        dress = function()
            return settings.dress
        end,
        walls = function()
            return settings.collision
        end,
        hide = function()
            return settings.hide
        end,
        report = function()
            return settings.report
        end,
    },
    log = log,
})

local restore = false
vise.events.on("vise.mods.restore_all", function()
    restore = true
end)

vise.on_tick(function(dt: number)
    if restore then
        restore = false
        Mod.stop(mod, "mods restored")
    end
    Mod.tick(mod, dt)

    local width, height = Screen.screen()
    if width and height then
        Draw.set_screen(width, height)
    end
    Draw.begin_frame(dt)
    local view = Mod.view(mod)
    local x, y, z = view.x, view.y, view.z
    if x and y and z then
        if view.labels then
            Prompts.list(view.labels, view.chosen or 1, "cross", x, y, z)
        elseif view.rows then
            Prompts.draw(view.rows, x, y, z)
        end
    end
    if #view.corner > 0 then
        Prompts.corner(view.corner)
    end
    if view.message then
        Prompts.message(view.message)
    end
    Draw.end_frame()
end)
