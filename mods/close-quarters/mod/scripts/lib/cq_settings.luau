--!strict
-- The mod's page in the VISE overlay. Its callbacks run while the game draws, so they only
-- change these values; the game is touched on the next tick.
export type Settings = { instant: boolean, dress: boolean, collision: boolean, hide: boolean, report: boolean }

local Settings = {}

local OPTIONS = {
    { id = "instant", key = "instant_rapport", label = "Instant rapport: every try goes well", default = false },
    { id = "dress", key = "auto_dress", label = "Get dressed when a scene ends", default = false },
    { id = "collision", key = "camera_collision", label = "Cameras stop at walls", default = true },
    { id = "hide", key = "hide_controls", label = "Hide the controls during scenes", default = false },
    { id = "report", key = "test_report", label = "Testing: write places and clips to the log", default = false },
}

function Settings.load(): Settings
    local settings: any = {}
    for _, option in OPTIONS do
        local kept = vise.storage.get(option.key)
        settings[option.id] = if type(kept) == "boolean" then kept else option.default
    end
    return settings
end

function Settings.draw(settings: Settings)
    vise.ui.text("Close Quarters")
    local all: any = settings
    for _, option in OPTIONS do
        local value, changed = vise.ui.checkbox(option.label, all[option.id])
        if changed then
            all[option.id] = value
            vise.storage.set(option.key, value)
        end
    end
end

return Settings
