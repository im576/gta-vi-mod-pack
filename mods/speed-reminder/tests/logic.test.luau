-- The reminder's timing rules, checked on mk_latch with the mod's settings.
local T = require("vise_test")
local Latch = require("mk_latch")

local function reminder()
    return Latch.new({ on_above = 65, off_at_or_below = 62, hold_seconds = 0.75 })
end

T.test("stays quiet at the limit", function()
    T.equal(Latch.step(reminder(), 65, 2), false)
end)

T.test("requires three quarters of a second above the limit", function()
    local r = reminder()
    T.equal(Latch.step(r, 68, 0.5), false)
    T.equal(Latch.step(r, 67, 0.25), true)
end)

T.test("a dip below the limit interrupts the countdown", function()
    local r = reminder()
    T.equal(Latch.step(r, 70, 0.5), false)
    T.equal(Latch.step(r, 64, 0.1), false)
    T.equal(Latch.step(r, 70, 0.5), false)
    T.equal(Latch.step(r, 70, 0.25), true)
end)

T.test("keeps the warning through small speed changes and clears at 62 mph", function()
    local r = reminder()
    T.equal(Latch.step(r, 70, 0.75), true)
    T.equal(Latch.step(r, 63, 0.5), true)
    T.equal(Latch.step(r, 62, 0.5), false)
    T.equal(Latch.step(r, 70, 0.5), false)
end)

T.test("losing the vehicle or a valid reading clears the warning", function()
    local r = reminder()
    T.equal(Latch.step(r, 70, 0.75), true)
    T.equal(Latch.step(r, nil, 0.05), false)
    T.equal(Latch.step(r, 70, 0.75), true)
    T.equal(Latch.step(r, math.huge, 0.05), false)
end)

T.test("ignores invalid elapsed time", function()
    local r = reminder()
    T.equal(Latch.step(r, 70, -1), false)
    T.equal(Latch.step(r, 70, math.huge), false)
    T.equal(Latch.step(r, 70, 0.75), true)
end)
