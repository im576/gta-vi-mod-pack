-- The real script with fake natives: that it asks the game the right things in the right form.
local T = require("vise_test")
local Draw = require("ui_kit_draw")
local Prompts = require("mk_prompts")

local PLAYER, PED = 1, 7
-- An adult whose 64-bit model key fits in a Luau number, which is all a fake can return.
local ADULT = 0x005EECF9D1881384

local function world(over: { [string]: any }?)
    T.reset()
    local facts: { [string]: any } = {
        ["PLAYER::PLAYER_PED_ID"] = { "h", PLAYER },
        ["ENTITY::DOES_ENTITY_EXIST"] = { "b", true },
        ["ENTITY::GET_ENTITY_COORDS"] = { "v3", { 10, 20, 30 } },
        ["ENTITY::GET_ENTITY_HEALTH"] = { "i32", 200 },
        ["ENTITY::GET_ENTITY_MAX_HEALTH"] = { "i32", 200 },
        ["ENTITY::GET_ENTITY_MODEL"] = { "u64", ADULT },
        ["ENTITY::GET_ENTITY_POPULATION_TYPE"] = { "u32", 4 },
        ["ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY"] = { "b", true },
        ["PED::GET_CLOSEST_PED"] = { "b", true },
        ["CAMERA::GET_GAMEPLAY_CAM_COORD"] = { "v3", { 10, 17, 31 } },
        ["CAMERA::GET_GAMEPLAY_CAM_ROT"] = { "v3", { 0, 0, 0.5 } },
        ["CAMERA::CREATE_CAMERA_WITH_PARAMS"] = { "i32", 77 },
        ["CAMERA::IS_GAMEPLAY_CAM_RENDERING"] = { "b", true },
        ["CAMERA::DOES_CAM_EXIST"] = { "b", true },
    }
    for name, fact in over or {} do
        facts[name] = fact
    end
    for name, fact in facts do
        T.fake(name, fact[1], fact[2])
    end
    T.fake_out_buf("PED::GET_CLOSEST_PED", 6, "u64", PED) -- the runner counts a v3 as two arguments
end

T.test("waits for the world, then lets L2 and Triangle speak to someone", function()
    world()
    T.pad_hold("LT")
    T.wait(8000)
    T.assert_not_called("PED::GET_CLOSEST_PED")
    T.assert_not_called("PAD::DISABLE_CONTROL_ACTION")
    T.wait(4000)
    T.assert_called("PAD::DISABLE_CONTROL_ACTION")
    T.pad_press("Y")
    T.wait(1500)
    local turned = T.calls("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32")
    T.equal(#turned, 2, "they turn to each other")
    T.pad_release("LT")
    T.wait(5000)
end)

T.test("CQ-022 speaks through the game's own voices, the player first", function()
    world({ ["AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE"] = { "b", true } })
    T.wait(12000)
    T.pad_hold("LT")
    T.wait(600)
    T.pad_press("Y")
    T.wait(4000)
    T.pad_release("LT")
    local spoken = T.calls("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h")
    T.equal(#spoken, 2, "one line each")
    T.equal(spoken[1][1], PLAYER)
    T.equal(spoken[2][1], PED)
    T.logged("voice compliment: ")
end)

T.test("CQ-004 holding R3 makes one camera in radians, and Circle removes it", function()
    world({ ["PED::GET_CLOSEST_PED"] = { "b", false } })
    T.wait(1000)
    T.pad_hold("RS")
    T.wait(1300)
    T.pad_release("RS")
    T.wait(200)
    local made = T.calls("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32")
    T.equal(#made, 1)
    T.near(made[1][3][3] or made[1][3].z, 0.5, 0.01, "yaw stays in radians")
    local shown = T.calls("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32")
    T.equal(shown[1][1], true)
    T.pad_press("B")
    T.wait(300)
    shown = T.calls("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32")
    T.equal(shown[#shown][1], false)
    T.equal(shown[#shown][3], 350)
    T.equal(T.call_count("CAMERA::DESTROY_CAM"), 1)
    local frozen = T.calls("ENTITY::FREEZE_ENTITY_POSITION", "h,b")
    T.equal(frozen[1][2], true)
    T.equal(frozen[#frozen][2], false)
end)

T.test("turning mods off gives the camera and the player back", function()
    world({ ["PED::GET_CLOSEST_PED"] = { "b", false } })
    T.wait(1000)
    T.pad_hold("RS")
    T.wait(1300)
    T.pad_release("RS")
    T.wait(200)
    vise.events.emit("vise.mods.restore_all", {})
    T.wait(300)
    T.equal(T.call_count("CAMERA::DESTROY_CAM"), 1)
end)

T.test("CQ-015 a child in front of the player gets no prompt at all", function()
    world({ ["ENTITY::GET_ENTITY_MODEL"] = { "u64", 0x0011223344556677 } })
    T.pad_hold("LT")
    T.pad_press("Y")
    T.wait(3000)
    T.pad_release("LT")
    T.assert_not_called("PAD::DISABLE_CONTROL_ACTION")
    T.assert_not_called("TASK::TASK_TURN_PED_TO_FACE_COORD")
end)

-- What the shared prompts draw ---------------------------------------------------------------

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
            if name == "text" then
                now.lowest = math.max(now.lowest, (select(3, ...)))
            end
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

local function drawn(draw: () -> ()): (number, number)
    local this: any = { draw = draw, count = 0, lowest = 0 }
    job = this
    T.wait(200)
    T.truthy(this.done)
    T.equal(this.why, nil)
    return this.count, this.lowest
end

local function on_screen(yes: boolean)
    T.reset()
    T.fake("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "b", yes)
    T.fake_out_buf("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", 3, "f32", 0.5)
    T.fake_out_buf("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", 4, "f32", 0.5)
end

T.test("draws the list beside a person and the controls in the corner", function()
    local labels = { "COMPLIMENT", "CHECK OUT", "TEASE", "PULL CLOSE", "HOLD HANDS" }
    on_screen(true)
    local few = drawn(function() Prompts.list({ labels[1] }, 1, "cross", 1, 2, 3) end)
    local many = drawn(function() Prompts.list(labels, 3, "cross", 1, 2, 3) end)
    T.truthy(few > 0)
    T.truthy(many >= few + 4, "one line each")
    on_screen(false)
    T.truthy(drawn(function() Prompts.list(labels, 3, "cross", 1, 2, 3) end) > 0, "an open list stays when they are behind the camera")
    local rows: any = {}
    for _, button in { "right", "LS", "R3", "L3", "up", "down", "R2", "square", "triangle", "circle" } do
        table.insert(rows, { button = button, label = "X" })
    end
    local count, lowest = drawn(function() Prompts.corner(rows) end)
    T.truthy(count >= #rows * 2)
    T.truthy(lowest > 700 and lowest < 850, "above the three rows the game uses itself")
    T.equal(drawn(function() Prompts.corner({}) end), 0)
end)
