--!strict
-- mk_driving: what the player is driving, read safely once per tick.
--
-- Builds on VISE's vehicle_helpers (vendored automatically by modkit) and adds the driver-seat
-- check: passengers get nil. Call only inside vise.on_tick; natives are unavailable during
-- script load and in UI callbacks.
--
--   local Driving = require("mk_driving")
--   local watch = Driving.watcher()
--   vise.on_tick(function(dt)
--       local state, changed = watch()
--       if state then vise.log(string.format("%.0f mph", state.mph)) end
--   end)

local VehicleHelpers = require("vehicle_helpers")

export type State = {
    ped: string,
    vehicle: string,
    mps: number,
    mph: number,
    kmh: number,
}

local Driving = {}

local DRIVER_SEAT = -1

local function call(name: string, sig: any, ...: any): (boolean, any)
    return pcall(vise.native.call, name, sig, ...)
end

-- Returns the player's ped handle, or nil.
function Driving.player_ped(): string?
    if not vise.native.available() then
        return nil
    end
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if not ok or not vise.native.handle_valid(ped) then
        return nil
    end
    return ped
end

-- Returns whether `ped` sits in the driver's seat of `vehicle`.
function Driving.is_driver(ped: string, vehicle: string): boolean
    local ok, driver = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", vehicle, DRIVER_SEAT)
    return ok and driver == ped
end

-- Returns the player's driving state, or nil when the player is on foot, a passenger, or the
-- speed cannot be read.
function Driving.read(): State?
    local ped = Driving.player_ped()
    if ped == nil then
        return nil
    end
    local vehicle = VehicleHelpers.current_vehicle(ped)
    if vehicle == nil or not Driving.is_driver(ped, vehicle) then
        return nil
    end
    local ok, mps = VehicleHelpers.get_speed_mps(vehicle)
    if not ok or type(mps) ~= "number" or mps ~= mps or mps < 0 or mps == math.huge then
        return nil
    end
    return {
        ped = ped,
        vehicle = vehicle,
        mps = mps,
        mph = VehicleHelpers.mps_to_mph(mps),
        kmh = VehicleHelpers.mps_to_kmh(mps),
    }
end

-- Returns a function that reads the state each call and also reports whether the driven
-- vehicle changed since the previous call (getting in, out, or switching vehicles).
function Driving.watcher(): () -> (State?, boolean)
    local previous: string? = nil
    return function()
        local state = Driving.read()
        local vehicle = if state then state.vehicle else nil
        local changed = vehicle ~= previous
        previous = vehicle
        return state, changed
    end
end

return Driving
