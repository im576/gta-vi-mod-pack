--!strict
-- The mod's page in the VISE overlay. Its callbacks run while the game draws, so they only
-- change these values; the game is touched on the next tick.
export type Settings = { drop_chance: number, start_with_cuffs: boolean, report: boolean, open_locker: boolean }

local Settings = {}

local CHANCE, START, REPORT = "officer_drop_chance", "test_start_with_cuffs", "test_report"
local DEFAULT_CHANCE = 25

function Settings.load(): Settings
    local chance = vise.storage.get(CHANCE)
    return {
        drop_chance = if type(chance) == "number" then math.clamp(chance, 0, 100) else DEFAULT_CHANCE,
        start_with_cuffs = vise.storage.get(START) == true,
        report = vise.storage.get(REPORT) == true,
        open_locker = false,
    }
end

function Settings.draw(settings: Settings, locker: boolean)
    vise.ui.text("Clothing & Handcuffs")
    if locker and vise.ui.button("Open locker") then
        settings.open_locker = true
    end
    local chance, moved = vise.ui.slider_int("Officers drop handcuffs (%)", settings.drop_chance, 0, 100)
    if moved then
        settings.drop_chance = chance
        vise.storage.set(CHANCE, chance)
    end
    local start, ticked = vise.ui.checkbox("Testing: always have handcuffs", settings.start_with_cuffs)
    if ticked then
        settings.start_with_cuffs = start
        vise.storage.set(START, start)
    end
    local report, changed = vise.ui.checkbox("Testing: write what the mod sees to the log", settings.report)
    if changed then
        settings.report = report
        vise.storage.set(REPORT, report)
    end
end

return Settings
