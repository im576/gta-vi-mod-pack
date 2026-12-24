--!strict
-- mk_latch: turns a noisy reading into a steady on/off state.
--
-- The latch turns on once the value has stayed above `on_above` for `hold_seconds`, and turns
-- off when the value drops to `off_at_or_below` or below. The gap between the two thresholds
-- keeps it from flickering around a single limit. A missing or invalid reading resets it.
--
--   local Latch = require("mk_latch")
--   local fast = Latch.new({ on_above = 65, off_at_or_below = 62, hold_seconds = 0.75 })
--   vise.on_tick(function(dt) if Latch.step(fast, speedMph, dt) then ... end end)
--
-- Game-independent: unit-test it without the game or any natives.

export type Options = {
    on_above: number,
    off_at_or_below: number,
    hold_seconds: number?,
}

export type Latch = {
    on_above: number,
    off_at_or_below: number,
    hold_seconds: number,
    held: number,
    active: boolean,
}

local Latch = {}

local function finite(x: number): boolean
    return x == x and x > -math.huge and x < math.huge
end

function Latch.new(options: Options): Latch
    local hold = options.hold_seconds or 0
    assert(finite(options.on_above) and finite(options.off_at_or_below), "mk_latch: thresholds must be finite numbers")
    assert(options.off_at_or_below <= options.on_above, "mk_latch: off_at_or_below must not exceed on_above")
    assert(finite(hold) and hold >= 0, "mk_latch: hold_seconds must be zero or more")
    return {
        on_above = options.on_above,
        off_at_or_below = options.off_at_or_below,
        hold_seconds = hold,
        held = 0,
        active = false,
    }
end

-- Feeds one reading. `elapsed` is the time since the last reading in seconds. Returns whether
-- the latch is on afterwards.
function Latch.step(latch: Latch, value: number?, elapsed: number): boolean
    if value == nil or not finite(value) then
        Latch.reset(latch)
    elseif latch.active then
        if value <= latch.off_at_or_below then
            Latch.reset(latch)
        end
    elseif value <= latch.on_above then
        latch.held = 0
    elseif finite(elapsed) and elapsed >= 0 then
        latch.held += elapsed
        latch.active = latch.held >= latch.hold_seconds
    end
    return latch.active
end

function Latch.reset(latch: Latch)
    latch.held = 0
    latch.active = false
end

return Latch
