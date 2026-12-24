-- Offline tests run in the VISE runner with a fake game. mk_sim gives you a small world with
-- peds and vehicles; vise_test gives you fakes, waits, logs, keys, and recorded native calls.
local T = require("vise_test")
local Sim = require("mk_sim")

T.test("reads nothing on foot", function()
    local world = Sim.new()
    world:ped({ player = true })
    world:run(500)
    T.assert_not_called("ENTITY::GET_ENTITY_SPEED")
end)

T.test("reads the speed while driving", function()
    local world = Sim.new()
    local me = world:ped({ player = true })
    local car = world:vehicle({ speed = 20 })
    world:enter(me, car)
    world:run(500)
    T.assert_called("ENTITY::GET_ENTITY_SPEED")
end)
