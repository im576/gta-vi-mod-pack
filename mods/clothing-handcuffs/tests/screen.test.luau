-- What the mod draws, and its testing lines written by the real script.
local T = require("vise_test")
local Draw = require("ui_kit_draw")
local Prompts = require("ch_prompts")

local ADULT = 0x005EECF9D1881384

local job: any = nil

vise.on_tick(function(dt: number)
    local now = job
    if now == nil then
        return
    end
    job = nil
    local real: any = {}
    for _, name in { "shape", "text", "icon", "line" } do
        real[name] = (Draw :: any)[name];
        (Draw :: any)[name] = function(...)
            now.count += 1
            return real[name](...)
        end
    end
    Draw.set_screen(1920, 1080)
    Draw.begin_frame(dt)
    local ok, problem = pcall(now.draw)
    Draw.end_frame()
    for name, f in real do
        (Draw :: any)[name] = f
    end
    now.done, now.why = true, if ok then nil else problem
end)

-- Runs `draw` for one frame and answers how many things it put on screen.
local function drawn(draw: () -> ()): number
    local this: any = { draw = draw, count = 0 }
    job = this
    T.wait(200)
    T.truthy(this.done)
    T.equal(this.why, nil)
    return this.count
end

local function on_screen(yes: boolean)
    T.reset()
    T.fake("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "b", yes)
    T.fake_out_buf("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", 3, "f32", 0.5) -- a v3 counts as two
    T.fake_out_buf("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", 4, "f32", 0.5)
end

local ROWS: any = {
    { button = "walk", label = "WALK" }, { button = "walk", label = "PICK UP", ring = 0 },
    { button = "right", label = "CLOTHING" }, { button = "back", label = "STRIP ALL", ring = 0.5 },
    { button = "cuff", label = "UNCUFF", ring = 1 },
}

T.test("draws the prompts beside a person and the label on dropped handcuffs", function()
    on_screen(true)
    T.truthy(drawn(function() Prompts.draw(ROWS, 1, 2, 3) end) > #ROWS)
    T.truthy(drawn(function() Prompts.tag("HANDCUFFS", 1, 2, 3) end) >= 4)
    on_screen(false)
    T.equal(drawn(function() Prompts.draw(ROWS, 1, 2, 3) end), 0, "behind the camera")
    T.equal(drawn(function() Prompts.tag("HANDCUFFS", 1, 2, 3) end), 0)
    T.truthy(drawn(function() Prompts.draw(ROWS, 1, 2, 3, true) end) > #ROWS, "someone carried is always there")
end)

T.test("the testing option writes who is closest to the log", function()
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", { 10, 20, 30 })
    T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", 8)
    T.fake("ENTITY::GET_ENTITY_MAX_HEALTH", "i32", 200)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", ADULT)
    T.fake("ENTITY::GET_ENTITY_POPULATION_TYPE", "u32", 4)
    T.fake("PED::GET_CLOSEST_PED", "b", true)
    T.fake_out_buf("PED::GET_CLOSEST_PED", 6, "u64", 7)
    -- An address nobody can read must not stop the mod.
    T.fake_out_buf("PED::GET_PED_NEARBY_PEDS", 2, "u64", 0x10)
    T.wait(13000)
    T.equal(T.log_count("closest: "), 0, "off until it is asked for")
    T.storage_seed("clothing_handcuffs", { test_report = true })
    T.reload("clothing_handcuffs")
    T.wait(14000)
    T.logged("closest: 0.0 m, model 005EECF9D1881384 adult, health 8/200, kind 4")
end)
