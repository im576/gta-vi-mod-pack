--!strict
-- mk_cooldown: lets something happen at most once per `seconds` of game time.
--
--   local Cooldown = require("mk_cooldown")
--   local honk = Cooldown.new(5)
--   vise.on_tick(function(dt)
--       Cooldown.tick(honk, dt)
--       if wantsToHonk and Cooldown.try(honk) then ... end
--   end)
--
-- Driven by tick time rather than the wall clock, so offline tests control it exactly.
-- Game-independent: unit-test it without the game or any natives.

export type Cooldown = {
    seconds: number,
    remaining: number,
}

local Cooldown = {}

function Cooldown.new(seconds: number, startReady: boolean?): Cooldown
    assert(seconds == seconds and seconds >= 0 and seconds < math.huge, "mk_cooldown: seconds must be zero or more")
    return { seconds = seconds, remaining = if startReady == false then seconds else 0 }
end

-- Advances the cooldown by `elapsed` seconds. Invalid elapsed times are ignored.
function Cooldown.tick(cooldown: Cooldown, elapsed: number)
    if elapsed == elapsed and elapsed > 0 and elapsed < math.huge then
        cooldown.remaining = math.max(0, cooldown.remaining - elapsed)
    end
end

function Cooldown.ready(cooldown: Cooldown): boolean
    return cooldown.remaining <= 0
end

-- Returns true and restarts the cooldown if it was ready, otherwise false.
function Cooldown.try(cooldown: Cooldown): boolean
    if cooldown.remaining > 0 then
        return false
    end
    cooldown.remaining = cooldown.seconds
    return true
end

function Cooldown.reset(cooldown: Cooldown)
    cooldown.remaining = 0
end

return Cooldown
