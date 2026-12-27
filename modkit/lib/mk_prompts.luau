--!strict
-- mk_prompts: the white button prompts our mods share, drawn like the game's own.
-- They float beside a person or a thing, or stack on the right above the game's own. A ringed button is
-- held, and the ring fills. Units are the UI kit's: the screen is 1080 high.
--
-- Buttons: cross, circle, square, triangle, up, down, left, right, L1, R1, L2, R2, L3, R3, LS, RS.
-- They follow the pad in the player's hands, so "cross" shows as A on an Xbox pad.
local Draw = require("ui_kit_draw")
local Screen = require("ui_kit_game")

-- `ring` makes it a hold and says how full it is. `faint` greys the row out.
export type Row = { button: string, label: string, ring: number?, faint: boolean? }

local Prompts = {}

local ICON = 30
local GAP = 28
local STEP = 45
local TEXT = 27
local BESIDE = 60 -- to the right of the body
local MARGIN = 60
local ABOVE_GAME = 230 -- the game's own prompts fill up to three rows below this
local RING_DOTS = 24
local LIST_ROWS = 7
local WHITE = { 255, 255, 255, 1 }
local FAINT = { 255, 255, 255, 0.35 }
local INK = { 20, 20, 20, 1 }
local SHADOW = { 0, 0, 0, 0.75 }
local TURN = { up = 180, right = -90, down = 0, left = 90 }
local DIM = 0.45
-- Clothing & Handcuffs names its buttons by what they do.
local FACE = { back = "circle", cuff = "square", walk = "triangle", accept = "cross" }
local XBOX = {
    circle = "btn_b", square = "btn_x", triangle = "btn_y", cross = "btn_a",
    L1 = "btn_lb", R1 = "btn_rb", L2 = "btn_lt", R2 = "btn_rt",
    L3 = "btn_l3", R3 = "btn_r3", LS = "btn_ls", RS = "btn_rs",
}

local function on_playstation(): boolean
    local pad = vise.input.pad_type()
    return pad == "dualsense" or pad == "dualshock"
end

-- PlayStation's symbols, drawn in ink on the white circle.
local function symbol(button: string, x: number, y: number)
    local a, b, mid = 8, ICON - 8, ICON / 2
    if button == "circle" then
        Draw.shape("circle", x + 7, y + 7, ICON - 14, ICON - 14, INK)
        Draw.shape("circle", x + 9.5, y + 9.5, ICON - 19, ICON - 19, WHITE)
    elseif button == "square" then
        Draw.frame(x + 8.5, y + 8.5, ICON - 17, ICON - 17, 2.5, INK)
    elseif button == "triangle" then
        Draw.line(x + mid, y + 7, x + b, y + b - 1, 2.5, INK)
        Draw.line(x + b, y + b - 1, x + a, y + b - 1, 2.5, INK)
        Draw.line(x + a, y + b - 1, x + mid, y + 7, 2.5, INK)
    else
        Draw.line(x + a + 1, y + a + 1, x + b - 1, y + b - 1, 2.5, INK)
        Draw.line(x + b - 1, y + a + 1, x + a + 1, y + b - 1, 2.5, INK)
    end
end

-- Shoulder buttons and sticks: a white key or disc with the button's own name on it.
local function named(button: string, x: number, y: number)
    local stick = string.sub(button, 2, 2) == "3" or string.sub(button, 2, 2) == "S"
    if stick then
        Draw.shape("circle", x, y, ICON, ICON, WHITE)
    else
        Draw.round_rect(x - 1, y + 3, ICON + 2, ICON - 6, 6, WHITE)
    end
    local name = if button == "LS" then "L" elseif button == "RS" then "R" else button
    Draw.text(name, x + (ICON - Draw.measure(name, 19, "condensed")) / 2, y + 5, { size = 19, face = "condensed", color = INK })
end

local function icon(name: string, x: number, y: number)
    local button = FACE[name] or name
    local art = XBOX[button]
    if art then
        local shoulder = #button == 2
        if on_playstation() or (shoulder and not Draw.has_icon(art)) then
            if shoulder then
                named(button, x, y)
            else
                Draw.shape("circle", x, y, ICON, ICON, WHITE)
                symbol(button, x, y)
            end
        else
            Draw.icon(art, x, y, ICON, ICON)
        end
        return
    end
    art = "btn_dpad_" .. button
    if Draw.icon_size(art) then
        Draw.icon(art, x, y, ICON, ICON)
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
function Prompts.draw(rows: { Row }, x: number, y: number, z: number, carrying: boolean?)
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
        Draw.set_alpha(if row.faint then DIM else 1)
        icon(row.button, left, row_y)
        if row.ring then
            ring(left, row_y, row.ring)
        end
        text(row.label, left + ICON + GAP, row_y + 1)
    end
    Draw.set_alpha(1)
end

-- A list beside a point in the world, like the one on a car's trunk: the chosen line is bright
-- with its button, and the others wait above and below it.
function Prompts.list(labels: { string }, chosen: number, button: string, x: number, y: number, z: number)
    local sx, sy = Screen.world_to_screen(x, y, z)
    if sx == nil or sy == nil then
        sx, sy = 0.55, 0.5
    end
    local widest = 0
    for _, label in labels do
        widest = math.max(widest, Draw.measure(label, TEXT, "condensed"))
    end
    local right = math.max(MARGIN, Draw.width() - MARGIN - ICON - GAP - widest)
    local left = math.clamp(sx :: number * Draw.width() + BESIDE, MARGIN, right)
    local first = math.clamp(chosen - LIST_ROWS // 2, 1, math.max(1, #labels - LIST_ROWS + 1))
    local last = math.min(#labels, first + LIST_ROWS - 1)
    local height = (last - first + 1) * STEP
    local top = math.clamp(sy :: number * 1080 - height / 2, MARGIN, 1080 - MARGIN - height)
    for i = first, last do
        local row_y = top + (i - first) * STEP
        Draw.set_alpha(if i == chosen then 1 else DIM)
        if i == chosen then
            icon(button, left, row_y)
        end
        text(labels[i], left + ICON + GAP, row_y + 1)
    end
    Draw.set_alpha(0.8)
    if first > 1 then
        Draw.shape("tri_down", left + ICON + GAP, top - 16, 14, 9, WHITE, 180)
    end
    if last < #labels then
        Draw.shape("tri_down", left + ICON + GAP, top + height, 14, 9, WHITE, 0)
    end
    Draw.set_alpha(1)
end

-- Rows on the right with the label left of the button, stacked above the corner where the game
-- shows the controls of whatever the player is doing.
function Prompts.corner(rows: { Row })
    local right = Draw.width() - 36 - ICON
    for i, row in rows do
        local row_y = 1080 - ABOVE_GAME - ICON - (#rows - i) * STEP
        Draw.set_alpha(if row.faint then DIM else 1)
        icon(row.button, right, row_y)
        if row.ring then
            ring(right, row_y, row.ring)
        end
        text(row.label, right - 18 - Draw.measure(row.label, TEXT, "condensed"), row_y + 1)
    end
    Draw.set_alpha(1)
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
