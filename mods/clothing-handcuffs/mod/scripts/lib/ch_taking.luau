--!strict
-- Takes garments off a person: one at a time, or a full outfit that goes together or stays
-- together. Without a locker they are just gone. With one they move into it: the locker is written first, so a failed save leaves everything
-- on. Whatever then stays on the person comes back out of the locker. Game-independent.
local Garments = require("ch_garments")
local Locker = require("ch_locker")

export type Reply = (ok: boolean, why: string?) -> ()
export type Clothes = {
    worn: (ped: string, reply: (pieces: { Garments.Piece }?, why: string?) -> ()) -> (),
    remove: (ped: string, garments: { Garments.Garment }, reply: Reply) -> (),
    -- Dresses someone: `off` comes off, `on` goes on, and the body is built again to match.
    change: (ped: string, off: { Garments.Piece }, on: { Garments.Piece }, reply: Reply) -> (),
    add_body: (ped: string, reply: Reply) -> (),
}
export type Result = "taken" | "gone" | "unsaved" | "stayed"
type Job = {
    ped: string,
    garments: { Garments.Garment },
    receipt: Locker.Receipt?,
    removed: boolean, -- the game accepted the removal
    returning: boolean, -- part of an outfit is going back on
    checking: boolean,
    left: number,
    done: (result: Result, garments: { Garments.Garment }) -> (),
}
export type Taking = {
    clothes: Clothes,
    locker: Locker.Locker?,
    exists: (ped: string) -> boolean,
    log: (string) -> (),
    job: Job?,
    undo: { Locker.Receipt }, -- takes that must still come back out of the locker
}

local Taking = {}

local ONE_SECONDS = 1 -- how long pieces may take to leave the person's list
local ALL_SECONDS = 2
local RETURN_SECONDS = 6

function Taking.new(clothes: Clothes, locker: Locker.Locker?, exists: (string) -> boolean, log: (string) -> ()): Taking
    return { clothes = clothes, locker = locker, exists = exists, log = log, job = nil, undo = {} }
end

function Taking.busy(taking: Taking): boolean
    return taking.job ~= nil
end

-- A different story was loaded: its locker has nothing to do with what was going on here.
function Taking.reset(taking: Taking)
    taking.job, taking.undo = nil, {}
end

local function finish(taking: Taking, job: Job, result: Result, garments: { Garments.Garment })
    taking.job = nil
    job.done(result, garments)
end

-- Splits a job's garments into those off and those still on, with the receipt for the latter.
local function sort(job: Job, pieces: { Garments.Piece }): ({ Garments.Garment }, { Garments.Garment }, Locker.Receipt)
    local receipt = job.receipt :: Locker.Receipt
    local off: { Garments.Garment }, on: { Garments.Garment } = {}, {}
    local back: Locker.Receipt = { generation = receipt.generation, packed = {} }
    for i, garment in job.garments do
        if Garments.wears(pieces, garment) then
            table.insert(on, garment)
            table.insert(back.packed, receipt.packed[i])
        else
            table.insert(off, garment)
        end
    end
    return off, on, back
end

local function settle(taking: Taking, job: Job, off: { Garments.Garment }, back: Locker.Receipt)
    if taking.locker and #back.packed > 0 and not Locker.undo(taking.locker, back) then
        table.insert(taking.undo, back)
    end
    finish(taking, job, if #off > 0 then "taken" else "stayed", off)
end

local function judge(taking: Taking, job: Job, pieces: { Garments.Piece }?, why: string?)
    if pieces == nil then
        if job.left > 0 then
            return
        elseif job.removed and not job.returning and not taking.exists(job.ped) then
            finish(taking, job, "taken", job.garments) -- they left the area after the removal went through
        else
            taking.log("kept the clothes on the person: " .. tostring(why))
            settle(taking, job, {}, job.receipt :: Locker.Receipt)
        end
        return
    end
    local off, on, back = sort(job, pieces)
    if job.returning then
        if #off == 0 or job.left <= 0 then
            settle(taking, job, off, back)
        end
    elseif #on == 0 then
        finish(taking, job, "taken", off)
    elseif job.left <= 0 then
        taking.log(string.format("%d of %d pieces stayed on the person", #on, #job.garments))
        if #off == 0 then
            settle(taking, job, off, back)
            return
        end
        -- Part of the outfit came off: put it back on, and only what won't go back stays taken.
        job.returning = true
        job.left = RETURN_SECONDS
        taking.clothes.change(job.ped, {}, off :: { any }, function(ok, problem)
            if not ok and taking.job == job then
                job.left = 0
                taking.log("couldn't put the outfit back: " .. tostring(problem))
            end
        end)
    end
end

local function check(taking: Taking)
    local job = taking.job
    if job == nil or job.receipt == nil or job.checking then
        return
    end
    job.checking = true
    taking.clothes.worn(job.ped, function(pieces, why)
        if taking.job == job then
            job.checking = false
            judge(taking, job, pieces, why)
        end
    end)
end

-- Takes the garments that are still worn. `done` hears what happened exactly once.
function Taking.start(taking: Taking, ped: string, garments: { Garments.Garment },
    done: (result: Result, garments: { Garments.Garment }) -> ())
    if taking.job then
        return
    elseif #taking.undo > 0 then
        done("unsaved", {})
        return
    end
    local job: Job = {
        ped = ped, garments = {}, receipt = nil, removed = false, returning = false,
        checking = false, left = if #garments > 1 then ALL_SECONDS else ONE_SECONDS, done = done,
    }
    taking.job = job
    taking.clothes.worn(ped, function(pieces)
        if taking.job ~= job then
            return
        end
        for _, garment in garments do
            if pieces and Garments.wears(pieces, garment) then
                table.insert(job.garments, garment)
            end
        end
        if #job.garments == 0 then
            finish(taking, job, "gone", {})
            return
        end
        local receipt: Locker.Receipt?, why = { generation = 0, packed = {} }, nil
        if taking.locker then
            receipt, why = Locker.add(taking.locker, job.garments)
        end
        if receipt == nil then
            taking.log("couldn't save clothing: " .. tostring(why))
            finish(taking, job, "unsaved", {})
            return
        end
        job.receipt = receipt
        taking.clothes.remove(ped, job.garments, function(ok, problem)
            if taking.job ~= job then
                return
            end
            job.removed = ok
            if not ok then
                job.left = 0 -- look once more before deciding: it may have come off anyway
                taking.log("removal: " .. tostring(problem))
            end
            check(taking)
        end)
    end)
end

function Taking.tick(taking: Taking, dt: number)
    while taking.locker and #taking.undo > 0 and Locker.undo(taking.locker, taking.undo[1]) do
        table.remove(taking.undo, 1)
    end
    local job = taking.job
    if job then
        job.left -= dt
        check(taking)
    end
end

return Taking
