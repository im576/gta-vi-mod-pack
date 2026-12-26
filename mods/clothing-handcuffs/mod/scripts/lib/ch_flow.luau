--!strict
-- The Clothing prompt and the garment prompts: which tap does what, and when a tap is dropped.
-- A tap counts only when it starts and ends on the same person with the same prompts showing.
-- Game-independent.
local Garments = require("ch_garments")

export type Buttons = { [string]: boolean } -- up, right, down, left, back, cuff, walk
export type Row = { button: string, label: string, ring: number? } -- ring: a hold, 0 to 1 full
export type Action = { kind: "open" | "back" | "take", garment: Garments.Garment? }
type Press = { at: number, open: boolean, garment: string?, dropped: boolean }
export type Flow = {
    open: boolean,
    target: string?,
    presses: { [string]: Press },
}

local Flow = {}

-- Holding D-pad right is the game's partner menu, and holding Circle or B is Strip All.
Flow.TAP_SECONDS = 0.35

local BUTTONS = { "up", "right", "down", "left", "back" }

function Flow.new(): Flow
    return { open = false, target = nil, presses = {} }
end

local function drop_presses(flow: Flow)
    for _, press in flow.presses do
        press.dropped = true
    end
end

function Flow.close(flow: Flow)
    flow.open = false
    drop_presses(flow)
end

-- One tick. `target` is nil while no prompt may show (nobody there, aiming, in a vehicle).
function Flow.step(flow: Flow, now: number, target: string?, slots: Garments.Slots, buttons: Buttons): Action?
    if target ~= flow.target then
        Flow.close(flow)
        flow.target = target
    end
    if next(slots) == nil and flow.open then
        Flow.close(flow)
    end

    local action: Action? = nil
    for _, name in BUTTONS do
        local press = flow.presses[name]
        if buttons[name] then
            if press == nil then
                local garment = if flow.open then slots[name] else nil
                flow.presses[name] = {
                    at = now,
                    open = flow.open,
                    garment = if garment then garment.id else nil,
                    dropped = target == nil,
                }
            end
            continue
        elseif press == nil then
            continue
        end
        flow.presses[name] = nil
        if action or press.dropped or now - press.at > Flow.TAP_SECONDS then
            continue
        end
        if not press.open then
            if name == "right" and next(slots) ~= nil then
                flow.open = true
                action = { kind = "open" }
                drop_presses(flow)
            end
        elseif name == "back" then
            Flow.close(flow)
            action = { kind = "back" }
        else
            local garment = slots[name]
            if garment and garment.id == press.garment then
                action = { kind = "take", garment = garment }
            end
        end
    end
    return action
end

-- True while the garment prompts own the D-pad and Circle/B: open, or a button pressed there
-- is still down, so letting go of Back never crouches.
function Flow.owns_buttons(flow: Flow): boolean
    if flow.open then
        return true
    end
    for _, press in flow.presses do
        if press.open then
            return true
        end
    end
    return false
end

return Flow
