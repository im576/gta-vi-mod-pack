-- What the locker writes into the story save.
local T = require("vise_test")
local Locker = require("ch_locker")

local KEY = "EE53790A78563412010000FF" -- item 0A7953EE

local function saved()
    local s: any = { generation = 1 }
    s.locker = Locker.new({
        get = function() return s.generation, s.blob, nil end,
        set = function(_, _, payload)
            s.blob = payload
            return true, nil
        end,
    })
    return s
end

T.test("a garment survives the round trip, with and without a look key", function()
    local s = saved()
    Locker.add(s.locker, { { item = "FFFFFFFF", key = "-", category = "00000001" } })
    Locker.add(s.locker, { { item = "0A7953EE", key = KEY, category = "B82D0DBA" } })
    T.equal(Locker.read(s.locker), {
        { count = 1, item = "0A7953EE", key = KEY, category = "B82D0DBA" },
        { count = 1, item = "FFFFFFFF", key = "-", category = "00000001" },
    })
end)

T.test("the same garment stacks and moves to the top", function()
    local s = saved()
    local coat = { item = "0A7953EE", key = KEY, category = "B82D0DBA" }
    Locker.add(s.locker, { coat })
    Locker.add(s.locker, { { item = "00000002", key = "-", category = "1B3E549C" } })
    Locker.add(s.locker, { coat })
    local rows = Locker.read(s.locker) :: any
    T.equal(#rows, 2)
    T.equal(rows[1].count, 2)
    T.equal(rows[1].item, "0A7953EE")
end)

T.test("an unreadable locker is refused and never overwritten", function()
    local s = saved()
    for _, bad in { "something else", "CHL1\nshort", "CHL1\n" .. string.rep("!", 22), "CHL1\n" .. string.rep("A", 22) .. "0" } do
        s.blob = bad
        T.equal(Locker.add(s.locker, { { item = "00000002", key = "-", category = "1B3E549C" } }), nil)
        T.equal(s.blob, bad)
    end
end)

T.test("fits 170 different garments in a story save and refuses the one that doesn't", function()
    local s = saved()
    local count = 0
    while count < 1000 do
        local item = { item = string.format("%08X", count + 1), key = KEY, category = "B82D0DBA" }
        if Locker.add(s.locker, { item }) == nil then
            break
        end
        count += 1
        vise.wait(0)
    end
    T.truthy(count >= 170 and #s.blob <= 4096, "stopped at " .. count)
    local rows, total = Locker.read(s.locker, 3)
    T.equal(total, count)
    T.equal(#(rows :: any), 3)
end)

T.test("undo after another story was loaded leaves that story alone", function()
    local s = saved()
    local item = { item = "00000002", key = "-", category = "1B3E549C" }
    local receipt = Locker.add(s.locker, { item }) :: any
    s.generation = 2
    T.equal(Locker.undo(s.locker, receipt), true)
    T.equal(#(Locker.read(s.locker) :: any), 1)
end)

T.test("a whole outfit goes in with one write and comes back out in part", function()
    local s = saved()
    local shirt = { item = "00000002", key = "-", category = "1B3E549C" }
    local pants = { item = "00000003", key = "-", category = "1D4C528A" }
    local receipt = Locker.add(s.locker, { shirt, pants, pants }) :: any
    local rows = Locker.read(s.locker) :: any
    T.equal(rows[1].item, "00000002")
    T.equal(rows[2].count, 2)
    T.equal(#(Locker.read(s.locker, 5, 2) :: any), 1, "the second page")
    receipt.packed = { receipt.packed[1], receipt.packed[2] }
    T.equal(Locker.undo(s.locker, receipt), true)
    rows = Locker.read(s.locker) :: any
    T.equal(#rows, 1)
    T.equal(rows[1].count, 1)
end)
