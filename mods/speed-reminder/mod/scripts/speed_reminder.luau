--!strict

local Driving = require("mk_driving")
local Latch = require("mk_latch")

local LIMIT_MPH = 65
local CLEAR_BELOW_MPH = 62
local HOLD_SECONDS = 0.75

local reminder = Latch.new({ on_above = LIMIT_MPH, off_at_or_below = CLEAR_BELOW_MPH, hold_seconds = HOLD_SECONDS })
local watch = Driving.watcher()
local banner: string? = nil

vise.on_tick(function(dt: number)
    local state, changed = watch()
    if changed then
        Latch.reset(reminder)
    end

    local wasActive = reminder.active
    local active = Latch.step(reminder, if state then state.mph else nil, dt)
    if active and state then
        banner = string.format("%.0f mph  |  %d mph reminder", state.mph, LIMIT_MPH)
        if not wasActive then
            vise.log("Speed Reminder: threshold reached")
        end
    else
        banner = nil
    end
end)

vise.ui.on_hud(function()
    local text = banner
    if text then
        vise.ui.draw_rect(24, 100, 250, 36, 0.08, 0.08, 0.08, 0.88, 6)
        vise.ui.draw_text(35, 109, text, 1.0, 0.83, 0.38, 1.0)
    end
end)
