--!strict
-- Fixture for the mk_sim and mk_driving tests: logs what it reads each half second.

local Driving = require("mk_driving")
local Cooldown = require("mk_cooldown")

local report = Cooldown.new(0.5)

vise.on_tick(function(dt: number)
    Cooldown.tick(report, dt)
    if not Cooldown.try(report) then
        return
    end
    local state = Driving.read()
    if state then
        vise.log(string.format("driving %.1f", state.mps))
    else
        vise.log("not driving")
    end
end)
