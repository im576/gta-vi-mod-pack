-- Who the mod may touch at all.
local T = require("vise_test")
local Adults = require("mk_adults")
local People = require("ch_people")

local function kind(name: string): string?
    return Adults.kind(string.sub(vise.mm3_64(name), 3))
end

T.test("only listed adults: no children, no named characters, nobody unknown", function()
    T.equal(kind("a_m_y_kl_genpop_casual_mixed_mid_00"), "A")
    T.equal(kind("a_f_x_aa_camperrvpark_casual_mixed_mid_00"), "A")
    T.equal(kind("s_m_x_kl_policedispatch_00"), "P")
    T.equal(kind("cs_tomas_kid"), nil)
    T.equal(kind("player_story000_00"), nil)
    T.equal(kind("a_new_model"), nil)
    T.equal(Adults.kind(""), nil)
end)

T.test("every rule about a person starts with that list", function()
    local base = {
        x = 1, y = 0, z = 0, fx = 1, fy = 0, speed = 0, health = 0, max_health = 200, dead = true, model = "",
        in_vehicle = false, cuffed = false, out_cold = false, up = false, active = false, alarmed = false,
        mission = false, carried = true,
    }
    local me = table.clone(base)
    me.x = 0
    T.equal(People.defenceless(base), false)
    base.dead, base.carried, base.up, base.health = false, false, true, 200
    T.equal(People.can_cuff(me, base), false)
    base.cuffed = true
    T.equal(People.can_uncuff(base), false)
    T.equal(People.can_walk(base), false)
    T.equal(People.officer(base), false)
end)
