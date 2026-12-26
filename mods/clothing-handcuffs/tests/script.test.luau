-- The real script with fake natives and a stand-in for the native plugin.
local T = require("vise_test")

local PLAYER, PED = 1, 7
-- An adult whose 64-bit model key fits in a Luau number, which is all a fake can return.
local ADULT = 0x005EECF9D1881384
local PLUGIN_SHIRT = "00000002 1B3E549C -;"
local BODY = "00000011 34596CE1 -;00000012 4E347DC1 -;"

local shirt = PLUGIN_SHIRT
local requests: { any } = {}
vise.events.on("clothing_handcuffs:worn", function(payload)
    table.insert(requests, payload)
    vise.events.emit("clothing_handcuffs:reply", { id = payload.id, ok = true, pieces = BODY .. shirt })
end)
local removes = 0
vise.events.on("clothing_handcuffs:remove", function(payload)
    removes += 1
    shirt = ""
    vise.events.emit("clothing_handcuffs:reply", { id = payload.id, ok = true })
end)

T.test("finds a downed person, reads their clothes and pauses only the D-pad's controls", function()
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", PLAYER)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", { 10, 20, 30 })
    T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", 8)
    T.fake("ENTITY::GET_ENTITY_MAX_HEALTH", "i32", 200)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", ADULT)
    T.fake("PED::GET_CLOSEST_PED", "b", true)
    T.fake_out_buf("PED::GET_CLOSEST_PED", 6, "u64", PED) -- the runner counts a v3 as two arguments
    T.wait(5000)
    T.equal(#requests, 0, "leaves a loading world alone")
    T.assert_not_called("PED::GET_CLOSEST_PED")
    for _ = 1, 70 do -- the runner can't read back a long list of calls, so stop at the first request
        if #requests > 0 then
            break
        end
        T.wait(100)
    end
    T.truthy(#requests > 0, "asked the plugin")
    T.equal(requests[1].ped, "07" .. string.rep("0", 30))
    T.assert_not_called("PAD::DISABLE_CONTROL_ACTION")

    local search = T.calls("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b")
    local close = 0
    for _, args in search do
        close += if math.abs(args[2] - 1.2) < 0.001 then 1 else 0
        T.equal(args[3], true)
        T.equal(args[4], true)
    end
    T.truthy(close > 0, "looks right around the player")

    T.pad_press("DPAD_RIGHT")
    T.wait(200)
    local paused = T.calls("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b")
    T.truthy(#paused > 0, "the prompts are open")
    T.equal(paused[1][1], 0)
    T.equal(paused[1][3], false)

    T.pad_press("DPAD_UP")
    T.wait(200)
    T.equal(removes, 1, "a tap takes the shirt off")

    T.pad_press("B")
    T.wait(200)
    local before = T.call_count("PAD::DISABLE_CONTROL_ACTION")
    T.wait(500)
    T.equal(T.call_count("PAD::DISABLE_CONTROL_ACTION"), before)
end)

T.test("someone who can still fight is left alone", function()
    T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", 150)
    T.wait(500)
    local before = #requests
    T.wait(3000)
    T.equal(#requests, before)
end)
