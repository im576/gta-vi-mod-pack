--!strict
-- One button that does one thing on a tap and another when held until its ring fills.
-- Only a press that starts while the prompt shows counts, and it is dropped for good when the
-- prompt changes under it. Game-independent.
export type Hold = { key: string?, down: boolean, held: number, live: boolean }

local Hold = {}

Hold.SECONDS = 1
Hold.TAP_SECONDS = 0.35

function Hold.new(): Hold
    return { key = nil, down = false, held = 0, live = false }
end

-- `key` names the prompt and the person it is for, or nil while it isn't showing.
function Hold.step(hold: Hold, dt: number, key: string?, down: boolean): ("tap" | "held")?
    if key ~= hold.key then
        hold.key = key
        hold.live = false
    end
    local was_down = hold.down
    hold.down = down
    if down and not was_down then
        hold.live = key ~= nil
        hold.held = 0
    elseif down then
        hold.held += dt
        if hold.live and hold.held >= Hold.SECONDS then
            hold.live = false
            return "held"
        end
    elseif was_down and hold.live then
        hold.live = false
        if hold.held <= Hold.TAP_SECONDS then
            return "tap"
        end
    end
    return nil
end

function Hold.drop(hold: Hold)
    hold.live = false
end

-- 0 to 1, for the ring.
function Hold.progress(hold: Hold): number
    return if hold.live and hold.down then math.min(1, hold.held / Hold.SECONDS) else 0
end

-- Past a tap: the game's own hold on this button must not start as well.
function Hold.is_holding(hold: Hold): boolean
    return hold.live and hold.down and hold.held > 0.2
end

return Hold
