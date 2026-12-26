--!strict
-- Draws the locker screen the way the game's own wardrobe looks (UI-04, REF-003): tabs across
-- the top, a dark panel on the left and a light bar on the selected row.
-- Units are the UI kit's: the screen is 1080 high.
local Draw = require("ui_kit_draw")
local Prompts = require("ch_prompts")
local Wardrobe = require("ch_wardrobe")

local View = {}

local PANEL: Draw.Color = { 20, 20, 38, 0.94 }
local TAB: Draw.Color = { 45, 45, 66, 0.85 }
local WHITE: Draw.Color = { 255, 255, 255, 1 }
local DIM: Draw.Color = { 255, 255, 255, 0.45 }
local INK: Draw.Color = { 20, 20, 30, 1 }
local WIDTH = 740
local TOP = 190
local ROW = 68
local VISIBLE = 10
local LEFT = 44

local function tabs(wardrobe: Wardrobe.Wardrobe)
    Draw.text("LOCKER", LEFT, 44, { size = 44, face = "condensed", color = WHITE })
    local x = LEFT
    for i, tab in Wardrobe.TABS do
        local width = Draw.measure(tab.label, 30, "condensed") + 40
        local selected = i == wardrobe.tab
        Draw.rect(x, 112, width, 50, if selected then WHITE else TAB)
        Draw.text(tab.label, x + 20, 121, { size = 30, face = "condensed", color = if selected then INK else WHITE })
        x += width + 6
    end
end

local function rows(wardrobe: Wardrobe.Wardrobe)
    local list = Wardrobe.shown(wardrobe)
    local first = math.clamp(wardrobe.cursor - VISIBLE // 2, 1, math.max(1, #list - VISIBLE + 1))
    for i = first, math.min(#list, first + VISIBLE - 1) do
        local entry = list[i]
        local y = TOP + 26 + (i - first) * ROW
        local selected = i == wardrobe.cursor
        local color = if selected then INK elseif wardrobe.unfit[entry.id] then DIM else WHITE
        if selected then
            Draw.rect(24, y, WIDTH - 48, ROW - 6, WHITE)
        end
        local kind = Wardrobe.region_name(entry.region)
        local right = Draw.measure(kind, 28)
        Draw.text(kind, WIDTH - 44, y + 16, { size = 28, color = color, align = "right" })
        local name = if entry.count > 1 then string.format("%s ×%d", entry.name, entry.count) else entry.name
        if wardrobe.trying == entry.id then
            Draw.shape("check", LEFT, y + 18, 26, 26, color)
            Draw.text(name, LEFT + 38, y + 16, { size = 28, color = color, max_width = WIDTH - 160 - right })
        else
            Draw.text(name, LEFT, y + 16, { size = 28, color = color, max_width = WIDTH - 120 - right })
        end
    end
    if #list == 0 then
        Draw.text(if #wardrobe.entries == 0 then "Nothing collected yet." else "Nothing of this kind yet.",
            LEFT, TOP + 42, { size = 28, color = DIM })
    else
        Draw.text(string.format("%d / %d", wardrobe.cursor, #list), LEFT, 924, { size = 26, color = DIM })
    end
end

function View.draw(wardrobe: Wardrobe.Wardrobe)
    Draw.rect(0, 0, WIDTH, 1080, PANEL)
    tabs(wardrobe)
    rows(wardrobe)
    if wardrobe.note then
        Draw.text(wardrobe.note, LEFT, 966, { size = 26, color = WHITE, max_width = WIDTH - 88 })
    end
    local entry = Wardrobe.shown(wardrobe)[wardrobe.cursor]
    local x = LEFT
    if entry then
        x = Prompts.hint("accept", if wardrobe.trying == entry.id then "WEAR" else "PREVIEW", x, 1018)
    end
    Prompts.hint("back", if wardrobe.before then "CHANGE BACK" else "CLOSE", x, 1018)
end

return View
