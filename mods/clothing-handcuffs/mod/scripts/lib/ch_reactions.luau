--!strict
-- What an awake person says and does when something happens to them. One short line at a time,
-- with quiet gaps, and never over a line someone is already speaking. Game-independent.
export type Kind = "cuffed" | "lifted" | "taken" | "stripped"
export type Voice = {
    quiet: (ped: string) -> boolean, -- nobody is speaking and no mission needs the subtitles
    say: (line: string) -> (),
    flinch: (ped: string) -> (),
    look: (ped: string) -> (),
}
export type Reactions = { voice: Voice, random: (number) -> number, wait: number, last: { [string]: number } }

local Reactions = {}

local GAP_SECONDS = 4
local LINES: { [string]: { string } } = {
    cuffed = { "What are you doing?", "Hey! What is this?", "Are you serious right now?", "What did I do?" },
    lifted = { "Put me down!", "Whoa, hey, put me down!", "Where are you taking me?", "Let go of me!" },
    taken = { "Hey, that’s mine!", "Give that back!", "Seriously?", "What do you want with that?" },
    stripped = { "You can’t be serious!", "Give me my clothes back!", "What is wrong with you?" },
}

function Reactions.new(voice: Voice, random: ((number) -> number)?): Reactions
    return { voice = voice, random = random or math.random :: any, wait = 0, last = {} }
end

function Reactions.tick(reactions: Reactions, dt: number)
    reactions.wait = math.max(0, reactions.wait - dt)
end

-- Call only for someone awake.
function Reactions.react(reactions: Reactions, kind: Kind, ped: string)
    if kind ~= "stripped" and kind ~= "taken" then
        reactions.voice.flinch(ped)
    end
    reactions.voice.look(ped)
    if reactions.wait > 0 or not reactions.voice.quiet(ped) then
        return
    end
    local lines = LINES[kind]
    local pick = reactions.random(#lines)
    if pick == reactions.last[kind] then
        pick = pick % #lines + 1
    end
    reactions.last[kind] = pick
    reactions.wait = GAP_SECONDS
    reactions.voice.say(lines[pick])
end

return Reactions
