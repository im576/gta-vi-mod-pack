--!strict
-- The white prompts beside a person, as in the UI references, drawn like the game's own.
-- A ringed button is held, and the ring fills. Units are the UI kit's: the screen is 1080 high.
local Draw = require("ui_kit_draw")
local Flow = require("ch_flow")
local Screen = require("ui_kit_game")

local Prompts = {}

local ICON = 30
local GAP = 28
local STEP = 45
local TEXT = 27
local BESIDE = 60 -- to the right of the body
local MARGIN = 60
local RING_DOTS = 24
local WHITE = { 255, 255, 255, 1 }
local FAINT = { 255, 255, 255, 0.35 }
local INK = { 20, 20, 20, 1 }
local SHADOW = { 0, 0, 0, 0.75 }
local TURN = { up = 180, right = -90, down = 0, left = 90 }
local XBOX = { back = "btn_b", cuff = "btn_x", walk = "btn_y", accept = "btn_a" }

local function on_playstation(): boolean
    local pad = vise.input.pad_type()
    return pad == "dualsense" or pad == "dualshock"
end

-- PlayStation's symbols, drawn in ink on the white circle.
local function symbol(button: string, x: number, y: number)
    local a, b, mid = 8, ICON - 8, ICON / 2
    if button == "back" then
        Draw.shape("circle", x + 7, y + 7, ICON - 14, ICON - 14, INK)
        Draw.shape("circle", x + 9.5, y + 9.5, ICON - 19, ICON - 19, WHITE)
    elseif button == "cuff" then
        Draw.frame(x + 8.5, y + 8.5, ICON - 17, ICON - 17, 2.5, INK)
    elseif button == "walk" then
        Draw.line(x + mid, y + 7, x + b, y + b - 1, 2.5, INK)
        Draw.line(x + b, y + b - 1, x + a, y + b - 1, 2.5, INK)
        Draw.line(x + a, y + b - 1, x + mid, y + 7, 2.5, INK)
    else
        Draw.line(x + a + 1, y + a + 1, x + b - 1, y + b - 1, 2.5, INK)
        Draw.line(x + b - 1, y + a + 1, x + a + 1, y + b - 1, 2.5, INK)
    end
end

local function icon(button: string, x: number, y: number)
    if XBOX[button] then
        if on_playstation() then
            Draw.shape("circle", x, y, ICON, ICON, WHITE)
            symbol(button, x, y)
        else
            Draw.icon(XBOX[button], x, y, ICON, ICON)
        end
        return
    end
    local name = "btn_dpad_" .. button
    if Draw.icon_size(name) then
        Draw.icon(name, x, y, ICON, ICON)
        return
    end
    -- Without the game's own icons the kit draws one plus for every direction.
    Draw.shape("circle", x, y, ICON, ICON, WHITE)
    Draw.shape("tri_down", x + 8, y + 8, ICON - 16, ICON - 16, INK, TURN[button])
end

-- A circle of short strokes, bright up to `full`, clockwise from the top.
local function ring(x: number, y: number, full: number)
    local mid, r = ICON / 2, ICON / 2 + 6
    for i = 1, RING_DOTS do
        local from = (i - 1) / RING_DOTS * 2 * math.pi
        local to = i / RING_DOTS * 2 * math.pi
        Draw.line(x + mid + r * math.sin(from), y + mid - r * math.cos(from),
            x + mid + r * math.sin(to), y + mid - r * math.cos(to), 3, if i <= full * RING_DOTS then WHITE else FAINT)
    end
end

local function text(label: string, x: number, y: number)
    Draw.text(label, x + 2, y + 2, { size = TEXT, face = "condensed", color = SHADOW })
    Draw.text(label, x, y, { size = TEXT, face = "condensed", color = WHITE })
end

-- Draws the rows beside a point in the world. Nothing while the point is off screen, unless
-- `carrying`: the person on the player's shoulder is always there.
function Prompts.draw(rows: { Flow.Row }, x: number, y: number, z: number, carrying: boolean?)
    local sx, sy = Screen.world_to_screen(x, y, z)
    if sx == nil or sy == nil then
        if not carrying then
            return
        end
        sx, sy = 0.55, 0.5
    end
    local widest = 0
    for _, row in rows do
        widest = math.max(widest, Draw.measure(row.label, TEXT, "condensed"))
    end
    local height = #rows * STEP
    local right = math.max(MARGIN, Draw.width() - MARGIN - ICON - GAP - widest)
    local left = math.clamp(sx :: number * Draw.width() + BESIDE, MARGIN, right)
    local top = math.clamp(sy :: number * 1080 - height / 2, MARGIN, 1080 - MARGIN - height)
    for i, row in rows do
        local row_y = top + (i - 1) * STEP
        icon(row.button, left, row_y)
        if row.ring then
            ring(left, row_y, row.ring)
        end
        text(row.label, left + ICON + GAP, row_y + 1)
    end
end

-- The name of a thing lying in the world, above a small dot where it is.
function Prompts.tag(label: string, x: number, y: number, z: number)
    local sx, sy = Screen.world_to_screen(x, y, z)
    if sx == nil or sy == nil then
        return
    end
    local left, top = sx :: number * Draw.width(), sy :: number * 1080
    Draw.shape("circle", left - 5, top - 5, 10, 10, SHADOW)
    Draw.shape("circle", left - 3, top - 3, 6, 6, WHITE)
    text(label, left - Draw.measure(label, TEXT, "condensed") / 2, top - TEXT - 14)
end

-- One button and its label at the bottom of a screen. Returns where the next one starts.
function Prompts.hint(button: string, label: string, x: number, y: number): number
    icon(button, x, y)
    text(label, x + ICON + 12, y + 1)
    return x + ICON + 12 + Draw.measure(label, TEXT, "condensed") + 40
end

-- One line near the bottom of the screen, above the subtitles.
function Prompts.message(line: string)
    text(line, (Draw.width() - Draw.measure(line, TEXT, "condensed")) / 2, 800)
end

return Prompts
