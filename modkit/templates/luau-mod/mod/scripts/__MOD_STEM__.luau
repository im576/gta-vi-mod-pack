--!strict
-- __MOD_NAME__
--
-- Natives work only inside vise.on_tick. Look them up with `modkit natives <words>` and copy
-- the signature it prints. Shared helpers: mk_driving, mk_latch, mk_cooldown, and VISE's own
-- libraries (vehicle_helpers, vise_helpers, math_helpers, ui_kit, ...). modkit bundles whatever
-- you require.

local Driving = require("mk_driving")

local watch = Driving.watcher()
local status: string? = nil

vise.on_tick(function(dt: number)
    local state, changed = watch()
    if state then
        status = string.format("%.0f mph", state.mph)
    else
        status = nil
    end
    if changed then
        vise.log("__MOD_NAME__: vehicle changed")
    end
end)

vise.ui.on_hud(function()
    local text = status
    if text then
        vise.ui.draw_text(24, 140, "__MOD_NAME__  " .. text, 1.0, 1.0, 1.0, 1.0)
    end
end)
