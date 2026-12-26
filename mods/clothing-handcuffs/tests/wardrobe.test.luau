-- The locker screen: trying on, wearing, changing back, and what never fits.
local T = require("vise_test")
local Locker = require("ch_locker")
local Wardrobe = require("ch_wardrobe")

local JACKET, SHIRT, PANTS, SHOES = "B82D0DBA", "1B3E549C", "1D4C528A", "D7C6BADD"
local BODY, HAIR = "34596CE1", "864B03AE"

local function piece(item: string, category: string)
    return { item = item, category = category, key = "-" }
end

local function screen()
    local w: any = {
        generation = 1, kept = 0, player = "me",
        on = { piece("00000011", BODY), piece("00000012", HAIR), piece("000000A1", SHIRT), piece("000000A2", PANTS) },
    }
    w.locker = Locker.new({
        get = function() return w.generation, w.blob, nil end,
        set = function(_, _, payload)
            w.blob = payload
            return true, nil
        end,
    })
    w.screen = Wardrobe.new(w.locker, {
        worn = function(_, reply) reply(table.clone(w.on), nil) end,
        change = function(_, off, on, reply)
            local function finish()
                for _, p in off do
                    for i, q in w.on do
                        if q.item == p.item then
                            table.remove(w.on, i)
                            break
                        end
                    end
                end
                for _, p in on do
                    if p.item ~= "000000FF" then -- the game drops this one without a word
                        table.insert(w.on, piece(p.item, p.category))
                    end
                end
                reply(true, nil)
            end
            if w.slow then w.finish = finish else finish() end
        end,
        keep = function() w.kept += 1 end,
    }, function() end)
    function w.run(down: string?)
        for _ = 1, 3 do
            Wardrobe.tick(w.screen, 0.05, w.player, if down then { [down] = true } else {})
        end
        Wardrobe.tick(w.screen, 0.05, w.player, {})
    end
    function w.wears(): string
        local out = {}
        for _, p in w.on do
            table.insert(out, string.sub(p.item, 7))
        end
        table.sort(out)
        return table.concat(out, " ")
    end
    function w.names(): string
        local out = {}
        for _, entry in Wardrobe.shown(w.screen) do
            table.insert(out, string.sub(entry.id, 7, 8) .. "x" .. entry.count)
        end
        return table.concat(out, " ")
    end
    Locker.add(w.locker, { piece("000000B1", SHIRT), piece("000000B2", JACKET), piece("000000B3", SHOES), piece("000000FF", PANTS) })
    Locker.add(w.locker, { piece("000000B3", SHOES) })
    return w
end

T.test("lists the locker newest first, by kind", function()
    local w = screen()
    Wardrobe.open(w.screen, "me")
    w.run()
    T.equal(w.names(), "B3x2 B1x1 B2x1 FFx1")
    w.run("right")
    T.equal(w.names(), "B1x1 B2x1")
    w.run("left")
    w.run("left")
    T.equal(w.names(), "", "accessories")
    w.run("down")
    w.run("accept")
    T.equal(w.wears(), "11 12 A1 A2")
end)

T.test("a second press wears it, and Back undoes only what was tried on", function()
    local w = screen()
    Wardrobe.open(w.screen, "me")
    w.run()
    w.run("down")
    w.run("accept")
    T.equal(w.wears(), "11 12 A2 B1", "the shirt replaced the shirt")
    T.equal(w.kept, 0)
    w.run("up")
    w.run("accept")
    T.equal(w.wears(), "11 12 A1 A2 B3", "each piece is tried with the player's own clothes")
    w.run("back")
    T.equal(w.wears(), "11 12 A1 A2")
    T.truthy(Wardrobe.is_open(w.screen))

    w.run("accept")
    w.run("accept")
    T.equal(w.kept, 1)
    w.run("back")
    T.equal(Wardrobe.is_open(w.screen), false)
    T.equal(w.wears(), "11 12 A1 A2 B3")
    T.equal(#(Locker.read(w.locker) :: any), 4, "worn pieces stay in the locker")
end)

T.test("a piece that won't go on is marked and the old clothes come back", function()
    local w = screen()
    Wardrobe.open(w.screen, "me")
    w.run()
    w.run("up") -- wraps to the last one
    w.run("accept")
    T.equal(w.wears(), "11 12 A1 A2")
    T.truthy(w.screen.note)
    T.equal(w.screen.trying, nil)
end)

T.test("presses wait for a slow change, and one that never comes gives up", function()
    local w = screen()
    w.slow = true
    Wardrobe.open(w.screen, "me")
    w.run()
    w.run("accept")
    w.run("back")
    T.truthy(Wardrobe.is_open(w.screen))
    w.finish()
    T.equal(w.wears(), "11 12 A1 A2 B3")
    T.truthy(w.screen.trying)
    w.run("back")
    for _ = 1, 170 do
        Wardrobe.tick(w.screen, 0.05, "me", {})
    end
    T.equal(w.screen.changing, nil)
end)

T.test("closes when the player gets busy or another story loads", function()
    local w = screen()
    Wardrobe.open(w.screen, "me")
    w.run()
    w.run("accept")
    w.player = nil
    w.run()
    T.equal(Wardrobe.is_open(w.screen), false)
    T.equal(w.wears(), "11 12 A1 A2", "what was only tried on comes off again")
    w.player = "me"
    Wardrobe.open(w.screen, "me")
    w.run()
    w.generation = 2
    w.run()
    T.equal(Wardrobe.is_open(w.screen), false)
end)

T.test("closing during a slow change still takes off what was only tried on", function()
    local w = screen()
    w.slow = true
    Wardrobe.open(w.screen, "me")
    w.run()
    w.run("accept")
    w.player = nil
    w.run()
    T.equal(Wardrobe.is_open(w.screen), false)
    w.finish()
    T.equal(w.wears(), "11 12 A1 A2 B3")
    w.finish()
    T.equal(w.wears(), "11 12 A1 A2")
end)

T.test("a button already down when it opens does nothing", function()
    local w = screen()
    Wardrobe.open(w.screen, "me")
    Wardrobe.tick(w.screen, 0.05, "me", { accept = true, back = true })
    Wardrobe.tick(w.screen, 0.05, "me", { accept = true, back = true })
    T.truthy(Wardrobe.is_open(w.screen))
    T.equal(w.screen.trying, nil)
end)
