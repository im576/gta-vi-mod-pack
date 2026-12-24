-- Whole drives in the simulated world: accelerating, cruising, braking, and passengers.
local T = require("vise_test")
local Sim = require("mk_sim")

local WARNING = "Speed Reminder: threshold reached"

T.test("warns once while accelerating onto the highway and cruising", function()
    local world = Sim.new()
    local me = world:ped({ player = true })
    local car = world:vehicle()
    world:enter(me, car)
    local before = T.log_count(WARNING)

    world:drive(car, { target_mps = 25, accel = 5 }) -- 56 mph: under the limit
    world:run(8000)
    T.equal(T.log_count(WARNING), before)

    world:drive(car, { target_mps = 33, accel = 3 }) -- 74 mph
    world:run(6000)
    T.equal(T.log_count(WARNING), before + 1)
    T.truthy(world:get(car).y > 200, "the car moved down the road")
end)

T.test("braking below 62 mph and speeding again warns a second time", function()
    local world = Sim.new()
    local me = world:ped({ player = true })
    local car = world:vehicle({ speed = 33 })
    world:enter(me, car)
    local before = T.log_count(WARNING)
    world:run(1500)
    T.equal(T.log_count(WARNING), before + 1)

    world:drive(car, { target_mps = 20, brake = 6 }) -- down to 45 mph
    world:run(3000)
    world:drive(car, { target_mps = 33, accel = 6 })
    world:run(4000)
    T.equal(T.log_count(WARNING), before + 2)
end)

T.test("a passenger in a speeding car gets no warning", function()
    local world = Sim.new()
    local me = world:ped({ player = true })
    local driver = world:ped()
    local car = world:vehicle({ speed = 35 })
    world:enter(driver, car, -1)
    world:enter(me, car, 0)
    local before = T.log_count(WARNING)
    world:run(3000)
    T.equal(T.log_count(WARNING), before)
    T.assert_not_called("ENTITY::GET_ENTITY_SPEED")
end)

T.test("getting out mid-warning clears it, and the next car starts fresh", function()
    local world = Sim.new()
    local me = world:ped({ player = true })
    local first = world:vehicle({ speed = 33 })
    world:enter(me, first)
    local before = T.log_count(WARNING)
    world:run(1500)
    T.equal(T.log_count(WARNING), before + 1)

    world:leave(me)
    world:run(500)
    local second = world:vehicle({ speed = 33 })
    world:enter(me, second)
    world:run(500)
    T.equal(T.log_count(WARNING), before + 1, "needs the full hold time in the new car")
    world:run(1000)
    T.equal(T.log_count(WARNING), before + 2)
end)
