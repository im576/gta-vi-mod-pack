--!strict
-- What people say: the game's own recorded lines, picked to fit the moment. Not every voice has
-- every line, so each moment names a few and the first one this voice has is said. The game
-- picks the take, moves the lips and shows its own subtitle if those are on.
-- `game` is cq_game, or a fake in the tests.
type Lines = { best: { string }, last: { string } }
export type Voice = { game: any, random: () -> number, log: (string) -> () }

local Voice = {}

local ANY_TAKE = 0xFFFFFFFF -- the game picks which recording of the line
local MANNER = 0xA7D938A5 -- SPEECH_PARAMS_BEAT, one the game's own scripts pass

-- `best` starts at a random one, so the same person doesn't always answer alike. `last` is
-- tried in order after that, and ends on lines other mods have heard most voices say.
Voice.LINES = {
    -- Jason or Lucia
    compliment = { best = { "generic_impressed", "greet_player_nice_outfit" }, last = { "greet_friendly" } },
    check_out = { best = { "check_that_out", "generic_impressed" }, last = { "whats_up", "greet_friendly" } },
    tease = { best = { "vocal_fx_mock", "insult_casual" }, last = { "vocal_fx_amused", "whats_up", "greet_response" } },
    trash = { best = { "insult_generic", "insult_outfit" }, last = { "insult_casual", "challenge_threaten", "generic_curse_med" } },
    call = { best = { "greet_shouted", "greet_player_high" }, last = { "whats_up", "greet_response", "greet_friendly" } },
    invite = { best = { "lets_do_this" }, last = { "generic_agree", "greet_friendly" } },
    -- The other person
    yes = { best = { "thanks_compliment", "thanks_friendly" }, last = { "generic_agree" } },
    receptive = { best = { "generic_interested", "yes_amused", "vocal_fx_amused" }, last = { "agree_friendly", "thanks_friendly" } },
    no = { best = { "generic_not_impressed", "thanks_wary" }, last = { "greet_reject", "greet_wary", "whatever_minor" } },
    over = { best = { "just_leave_me", "player_too_close", "whatever_final" }, last = { "just_stop", "too_close", "goodbye_wary", "insult_response" } },
    angry = { best = { "whats_your_problem", "insult_response" }, last = { "fuck_you_back", "go_to_hell", "generic_curse_high" } },
    shoved = { best = { "defensive_shove", "whats_your_problem" }, last = { "attacked_reaction", "insult_response", "generic_curse_high" } },
    pose = { best = { "vocal_fx_amused", "generic_impressed" }, last = { "yes_amused", "greet_response" } },
    agree = { best = { "agree_friendly", "yes_amused" }, last = { "generic_agree", "thanks_friendly" } },
    bye = { best = { "goodbye_friendly", "goodbye_response" }, last = { "greet_friendly_farewell", "thanks_friendly" } },
    police = { best = { "thanks_compliment", "thanks_wary" }, last = { "law_interact_move_along", "move_along", "greet_dismissive" } },
} :: { [string]: Lines }

-- The number the game knows a line by: the usual name hash without its last three steps.
function Voice.number(name: string): number
    local h = 0
    for i = 1, #name do
        h = bit32.band(h + string.byte(name, i), 0xFFFFFFFF)
        h = bit32.band(h + bit32.lshift(h, 10), 0xFFFFFFFF)
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    return h
end

-- What the game is handed for one line, filled in the way its own scripts do. `to` is the handle
-- of the person spoken to.
function Voice.request(line: number, to: string): buffer
    local request = buffer.create(0x80)
    buffer.writeu32(request, 0x10, line)
    buffer.writeu32(request, 0x18, ANY_TAKE)
    buffer.writeu32(request, 0x1C, MANNER)
    buffer.writeu32(request, 0x24, 4)
    buffer.writeu32(request, 0x28, 2)
    buffer.writestring(request, 0x2C, to, 16)
    buffer.writeu32(request, 0x40, 2)
    buffer.writeu32(request, 0x44, 0x00010101)
    return request
end

function Voice.new(game: any, random: () -> number, log: (string) -> ()): Voice
    return { game = game, random = random, log = log }
end

-- `ped` says something for this moment to `to`. False when their voice has nothing for it, or
-- the story is talking: then the gesture speaks for itself.
function Voice.say(voice: Voice, moment: string, ped: string, to: string): boolean
    local lines = Voice.LINES[moment]
    if voice.game.conversation() then
        return false
    end
    local tries: { string } = {}
    local from = math.min(#lines.best - 1, math.floor(voice.random() * #lines.best))
    for i = 0, #lines.best - 1 do
        table.insert(tries, lines.best[(from + i) % #lines.best + 1])
    end
    for _, name in lines.last do
        table.insert(tries, name)
    end
    for _, name in tries do
        if voice.game.speak(ped, Voice.number(name), to) then
            voice.log("voice " .. moment .. ": " .. name)
            return true
        end
    end
    voice.log("voice " .. moment .. ": none")
    return false
end

return Voice
