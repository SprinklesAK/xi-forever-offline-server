-----------------------------------
-- Squad requests (XI Forever v0.3.3): what happens after a party chat line like "sneak", "all haste" or "poppelle cure me" was read.
--
-- squad_logic.lua (the thin chat layer) reads the words and asks this file at two points:
--   SQUAD_REQ.mayAnswer(player, mate)   may this mate answer a chat order at all?
--   SQUAD_REQ.cast(...)                 the asking, claiming and answering of one spell request
-- Everything here is a fix of something the party chat did wrong (docs: PARTY_REQUESTS_AUDIT, items G1 to G20), each one in its own
-- section below, and each one is switched off by one setting, so a player who wants the exact v0.3.2 behavior has it:
--
--   !sqreq              what is on
--   !sqreq off | on     all of the fixes (character variable SQREQ_OFF, default: on)
--   !sqreq more on|off  the extras that change what a line means: looser words, groups, best spell, ... (default: on since v0.3.3a; `!sqreq more off` turns them off, character variable SQREQ_MORE_OFF)
--
-- With the fixes off, or with this file removed from init.txt, squad_logic.lua does exactly what it did before.
-- Hot reloadable (tools/squads/hot_reload). Load order: after squad_logic.lua.
-----------------------------------
require('modules/module_utils')

xi = xi or {}
xi.squad = xi.squad or {}

SQUAD_REQ = SQUAD_REQ or {}
local R = SQUAD_REQ

R.version = 1

-----------------------------------
-- settings
-----------------------------------
local function charVar(player, name)
    local ok, value = pcall(function()
        return player:getCharVar(name)
    end)

    if ok and type(value) == 'number' then
        return value
    end

    return 0
end

-- the fixes are on unless the player turned them off
function R.on(player)
    return charVar(player, 'SQREQ_OFF') ~= 1
end

-- the extras that change what a line means are on unless the player turned them off (!sqreq more off). v0.3.3a: on by default;
-- SQREQ_MORE_OFF = 1 is "turned off" (an unset character variable reads 0, so "off" has to be the stored value)
function R.more(player)
    return R.on(player) and charVar(player, 'SQREQ_MORE_OFF') ~= 1
end

-----------------------------------
-- G15: a mate that is stopped does not answer chat orders
-- "!idle on" (squad_idle.lua) and Actions OFF (squad_actions.lua) set SQUAD_IDLE: that mate does nothing until you let it. A mate that
-- another system owns (ADDON_OWNED, set by the hook in squad.lua) acts through that system's own lines, not through a chat order.
-----------------------------------
function R.mayAnswer(player, mate)
    if not R.on(player) then
        return true
    end

    local ok, idle, owned = pcall(function()
        return mate:getLocalVar('SQUAD_IDLE'), mate:getLocalVar('ADDON_OWNED')
    end)

    if ok and ((idle or 0) ~= 0 or (owned or 0) ~= 0) then
        return false
    end

    return true
end

-----------------------------------
-- the request: ask the mates, claim it, answer it
-----------------------------------
local function now()
    return os.time()
end

local function idOf(entity)
    local ok, id = pcall(function()
        return entity:getID()
    end)

    return ok and id or 0
end

-- the failure that explains most: not ready beats too far beats no target beats busy beats "I do not know that" (the same order as
-- squad_logic.lua; "far" is B9, 2026-11-27: a valid target out of the spell's reach)
local RANK = { notready = 5, far = 4, refused = 3, notarget = 3, busy = 2 } -- (refused, 2026-11-28: the target does not take it)

local function rank(result)
    return RANK[result] or 1
end

-- (2026-12-09, one chat pipeline) a bot player of the party: a member that answers in its own words (xi.bots.requestReply), not
-- through a squad voice pack. (unification phase 5a) its requests run here, as a squad mate's (squad.cpp trySquadCast)
function R.isBot(entity)
    local ok, bot = pcall(function()
        return BotIsBot ~= nil and BotIsBot(entity:getID())
    end)

    return ok and bot == true
end

-- what a bot says when it cannot do a request (the squad mates say it through their voice packs: squad.lua onSpellCommand)
R.BOT_REPLY = R.BOT_REPLY or {
    cast = 'sure, %s', unknown = "can't do %s, sorry", notready = '%s is not ready yet, or not enough mp', notarget = 'nothing to cast %s on',
    busy = 'busy, ask %s again in a sec', far = 'too far away for %s', refused = '%s would not take on that one',
}

-- what a bot says to a job ability asked of it in party chat (squad.lua onAbilityCommand; the squad mates have voice packs)
R.BOT_ABILITY = R.BOT_ABILITY or {
    cast = 'ok', notready = 'not ready yet', notarget = 'nothing to use that on', busy = "can't do that right now",
    unknown = "can't do that right now",
}

local function pretty(name)
    local text = tostring(name):gsub('_', ' ')
    text = text:gsub('(%a)([%w]*)', function(first, rest)
        local word = first .. rest
        if word:match('^[ivxIVX]+$') then
            return word:upper()
        end

        return first:upper() .. rest
    end)

    return text
end

local function report(player, mate, spellName, result)
    if R.isBot(mate) and xi.bots ~= nil and xi.bots.requestReply ~= nil then
        xi.bots.requestReply(mate, string.format(R.BOT_REPLY[result] or R.BOT_REPLY.unknown, pretty(spellName)))
        return
    end

    local handler = xi.squad.onSpellCommand
    if type(handler) == 'function' then
        local ok, err = pcall(handler, player, mate, spellName, result)
        if not ok then
            print('[squad_requests] onSpellCommand failed: ' .. tostring(err))
        end
    end
end

-- Lines of this file's own (squad.lua's voices have none for these events). Printed in party chat as the mate, like every Squads line.
R.LINES = R.LINES or {}
R.LINES.selfonly = {
    '{spell} only works on whoever casts it, I cannot put it on you.',
    'I cannot cast {spell} on you, it only takes the caster.',
}

R.LINES.noraise = {
    'Nobody is down, there is nobody to raise.',
    'You are standing and so is everyone else, no Raise needed.',
}

R.LINES.already = {
    '{who} already has {spell}.',
    '{spell} is already on {who}.',
}
R.LINES.noneed = {
    'There is nothing to cure on {who}.',
    '{who} does not need {spell} right now.',
}
R.LINES.standing = {
    '{who} is standing, no Raise needed.',
}
R.LINES.refuse = {
    '{why}',
}
R.LINES.fed = {
    'Nobody is hungry, everyone has eaten.',
    'We are fed, nothing more to eat right now.',
}
R.LINES.failed = {
    'That {spell} did not land.',
    '{spell} fizzled, it did not take. Ask again.',
}
-- (B9 / B11, 2026-11-27) the request was received, the cast comes once the caster is close enough; then what happened
R.LINES.approach = {
    'On my way: {spell} on {who} once I am close enough.',
    'Coming over for {spell} on {who}.',
}
R.LINES.stepin = {
    'Getting closer for {spell}, stay near me.',
    '{spell} as soon as I am next to you.',
}
R.LINES.far = {
    '{who} is too far away for {spell} ({dist} yalms, I reach {reach}){why}.',
}
R.LINES.deferfail = {
    'No {spell} after all: {why}.',
}
-- (2026-12-09, shorthand list) "tele" alone names no place: a White Mage of the party asks which one
R.LINES.whichtele = {
    'Which teleport? Holla, Dem, Mea, Yhoat, Altep or Vahzl.',
}
-- (squad_cast_approach.h Why, for the log line of a request part that was not done: finish)
R.DEFER_WHY = { [1] = 'range', [2] = 'timeout', [3] = 'combat', [4] = 'target', [5] = 'notready', [6] = 'busy' }
R.WHY_TEXT = { [1] = 'I could not get close enough', [2] = 'I could not get there in time', [3] = 'a fight started',
               [4] = 'the target changed (gone, up again, or in another area)', [5] = 'not enough MP, or it is still recasting',
               [6] = 'I was busy with something else when I got there' }

local function say(player, mate, event, vars)
    local lines = R.LINES[event]
    if lines == nil or #lines == 0 then
        return
    end

    local text = lines[math.random(#lines)]
    text = text:gsub('{(%w+)}', function(key)
        return tostring((vars or {})[key] or '')
    end)

    -- (2026-12-09, Discord "Squad Mate Erase": "you does not need Erase right now") the lines are written for a name; when
    -- the person is you, the verb follows, and a line that starts with it starts with a capital
    if vars ~= nil and (vars.who == 'you' or vars.who == 'You') then
        text = text:gsub('([Yy]ou) does ', '%1 do '):gsub('([Yy]ou) has ', '%1 have '):gsub('([Yy]ou) is ', '%1 are ')
        text = text:gsub('^you', 'You')
    end

    if R.isBot(mate) and xi.bots ~= nil and xi.bots.requestReply ~= nil then
        xi.bots.requestReply(mate, text)
        return
    end

    pcall(function()
        player:printToPlayer(text, 4, mate:getPacketName())
    end)
end

-- what the spell can be cast on: 'enemy' | 'dead' | 'party' | 'self' | '' (the binding of the rebuilt squad.cpp is missing: leave the line to squad_logic.lua)
local function kindOf(spellId)
    local f = rawget(_G, 'SquadSpellKind')
    if type(f) ~= 'function' then
        return ''
    end

    local ok, kind = pcall(f, spellId)
    return ok and kind or ''
end

-----------------------------------
-- G16: typing the same line again does not cast again
-- A cast that was accepted keeps (spell, person) taken while it is being cast and a moment after. A repeat of the line
-- finds it taken and is ignored; before, a mate that was mid-cast answered "busy" and the NEXT mate cast the same spell on the same person. Attack spells are not claimed (casting "stone" again is a new nuke, and the recast already limits it).
-----------------------------------
R.CLAIM_PAD = 2 -- seconds after the cast time
R.claims = R.claims or {} -- [player id] = { ['spell:target'] = until }

-- the cast time of a spell in seconds (the server's spell table: milliseconds); 5 when it cannot be read
local function castSeconds(spellId)
    local ok, seconds = pcall(function()
        local ms = GetSpell(spellId):getCastTime()
        return ms > 100 and ms / 1000 or ms
    end)

    if ok and type(seconds) == 'number' and seconds > 0 then
        return math.min(seconds, 30)
    end

    return 5
end

local function claimKey(spellId, target)
    return tostring(spellId) .. ':' .. tostring(idOf(target))
end

function R.taken(player, spellId, target)
    local mine = R.claims[idOf(player)]
    local untilT = mine ~= nil and mine[claimKey(spellId, target)] or nil
    return untilT ~= nil and untilT > now()
end

-- (2026-12-07, manual test: "protect all" answered by a bot while the player's own Protect rule cast on the members it had not
-- reached yet; one writer since 2026-12-09, unification phase 5a) the spell a request has a member cast is claimed on its target
-- for the gambit engine of every other character and squad mate (GAMBIT_CLAIM_*, gambits_cast_policy.cpp ClaimedByRequest):
-- their rules leave that spell (its family) on that target to the member. untilT: os.time() seconds; 0 lets the claim go (only
-- when it is still this member's)
function R.claimTarget(target, spellId, member, untilT)
    if target == nil or member == nil then
        return
    end

    pcall(function()
        if untilT == 0 then
            if
                target:getLocalVar('GAMBIT_CLAIM_BY') == member:getID() and
                target:getLocalVar('GAMBIT_CLAIM_SPELL') == spellId
            then
                target:setLocalVar('GAMBIT_CLAIM_UNTIL', 0)
            end

            return
        end

        target:setLocalVar('GAMBIT_CLAIM_SPELL', spellId)
        target:setLocalVar('GAMBIT_CLAIM_FAMILY', GetSpell(spellId):getSpellFamily())
        target:setLocalVar('GAMBIT_CLAIM_BY', member:getID())
        target:setLocalVar('GAMBIT_CLAIM_UNTIL', untilT)
    end)
end

-- caster (optional): who casts it. (2026-12-09, one chat pipeline) the claim is also put on the target for the gambit engines
-- (R.claimTarget): a bot's or your own rule no longer casts the same buff on a member a squad mate is walking to
function R.claim(player, spellId, target, caster)
    local key = idOf(player)
    local mine = R.claims[key] or {}
    R.claims[key] = mine
    for k, untilT in pairs(mine) do
        if untilT <= now() then
            mine[k] = nil
        end
    end

    mine[claimKey(spellId, target)] = now() + castSeconds(spellId) + R.CLAIM_PAD
    R.claimTarget(target, spellId, caster, now() + castSeconds(spellId) + R.CLAIM_PAD)
end

-----------------------------------
-- G5: the acknowledgement comes when the cast landed, and a cast that did not land is said so
-- Before, "On it: Sneak!" came the moment the engine accepted the cast; an interrupt, a mate that died or an out of range target ended in
-- silence after a cheerful line. For the spells that leave an effect on the target (Sneak, Invisible, Haste, Protect, ...) the mate now
-- answers when the effect is on, after the cast time. Not landed after that: one line saying so, and the claim of G16 is let go so asking again
-- works. Spells without a visible effect (Cure, Raise, attacks) are answered at accept, as before: nothing can be read to say more.
-- (2026-12-09, unification phase 5a: from the bots' request runner, for squad mates and bots alike) a cast counts once it went on
-- its recast: one that was interrupted or never started is cast again, up to R.CAST_TRIES times, before that line (step below).
-----------------------------------
R.EFFECT = R.EFFECT or {
    sneak = 'SNEAK', invisible = 'INVISIBLE', deodorize = 'DEODORIZE', haste = 'HASTE', protect = 'PROTECT', shell = 'SHELL', blink = 'BLINK',
    stoneskin = 'STONESKIN', phalanx = 'PHALANX', regen = 'REGEN', refresh = 'REFRESH', aquaveil = 'AQUAVEIL',
}
-- (B11, 2026-11-27) the Bar spells and their -ra versions: "On it" only once the effect is on (before: said the moment the
-- request was taken, so a Bar-ra that never got cast after the step in still had its "On it")
for single, party in pairs({ barfire = 'barfira', barblizzard = 'barblizzara', baraero = 'baraera', barstone = 'barstonra',
                             barthunder = 'barthundra', barwater = 'barwatera', barsleep = 'barsleepra', barpoison = 'barpoisonra',
                             barparalyze = 'barparalyzra', barblind = 'barblindra', barsilence = 'barsilencera',
                             barpetrify = 'barpetra', barvirus = 'barvira' }) do
    R.EFFECT[single] = R.EFFECT[single] or single:upper()
    R.EFFECT[party] = R.EFFECT[party] or single:upper()
end
R.LAND_TRIES = 3 -- looks at the target: one second after the cast time, then every two seconds

local function effectOf(spellName)
    local base = tostring(spellName):gsub('_[ivx]+$', '')
    local name = R.EFFECT[base]
    return name ~= nil and xi.effect ~= nil and xi.effect[name] or nil
end

-- (2026-12-09, one chat pipeline) one table of the effect that proves a requested cast landed, for squad mates and bots: the
-- spell's name (R.EFFECT, the mates' table) and, for the families whose every spell leaves one effect, its family
-- (xi.magic.spellFamily; the bots' table had the family numbers). Read when a request's cast is checked (step: checkCast).
R.FAMILY_EFFECT = R.FAMILY_EFFECT or {
    PROTECT = 'PROTECT', PROTECTRA = 'PROTECT', SHELL = 'SHELL', SHELLRA = 'SHELL', HASTE = 'HASTE', REGEN = 'REGEN', REFRESH = 'REFRESH',
    PHALANX = 'PHALANX',
}

function R.landingEffect(spellId, spellName)
    local byName = spellName ~= nil and effectOf(string.lower(tostring(spellName)):gsub(' ', '_')) or nil
    if byName ~= nil then
        return byName
    end

    local ok, family = pcall(function()
        return GetSpell(spellId):getSpellFamily()
    end)

    for name, effect in pairs(R.FAMILY_EFFECT) do
        if
            ok and
            xi.magic ~= nil and
            xi.magic.spellFamily ~= nil and
            xi.magic.spellFamily[name] == family and
            xi.effect ~= nil
        then
            return xi.effect[effect]
        end
    end

    return nil
end

function R.release(player, spellId, target)
    local mine = R.claims[idOf(player)]
    if mine ~= nil then
        mine[claimKey(spellId, target)] = nil
    end
end

-----------------------------------
-- (B9 / B11, 2026-11-27) a cast that starts later: the member walks in to a body out of reach (approach) or steps in for an area
-- spell (stepin). The request is answered as received at once; the outcome is read from the member's local vars
-- (squad_cast_approach.h: SQUAD_DEFER_SPELL / _STATE 2 cast, 3 failed / _WHY), then the usual acknowledgement (landing check)
-- or a line saying why it did not happen (step below).
-----------------------------------
R.DEFER_TRIES = 20 -- one look a second (the walk gives up after 10 s, a step in after 4-7 s)

-- (B9) "too far": how far, and the reach of the spell (the player rule: its range plus both hitboxes, about +1)
function R.sayFar(player, mate, spellName, spellId, target)
    -- (squad.cpp writes the distance and the reach in tenths of a yalm when it answers "far")
    local okD, dist = pcall(function() return mate:getLocalVar('SQUAD_FAR_DIST') / 10 end)
    local okR, reach = pcall(function() return mate:getLocalVar('SQUAD_FAR_REACH') / 10 end)
    if not okD or dist <= 0 then
        okD, dist = pcall(function() return mate:checkDistance(target or player) end)
    end

    reach = (okR and reach > 0) and reach or 20

    local why = ''
    local okE, engaged = pcall(function() return player:isEngaged() or mate:isEngaged() end)
    if okE and engaged then
        why = ', and I do not leave a fight for it'
    elseif mate:getLocalVar('SQUAD_CAMP') ~= 0 then
        why = ', and I am holding the camp'
    end

    say(player, mate, 'far', { who = target ~= nil and target ~= player and tostring(target:getName()):gsub('_', ' ') or 'You',
        spell = pretty(spellName), dist = okD and math.floor(dist + 0.5) or '?', reach = math.floor(reach + 0.5), why = why })
end

-- G9: the first person of your party who is knocked out, in the same zone (a squad mate cannot be raised: it is called again)
local function firstFallen(player)
    local ok, party = pcall(function()
        return player:getPartyWithTrusts()
    end)

    for _, member in pairs(ok and party or {}) do
        local isPlayer = member:getObjType() == xi.objType.PC
        if isPlayer and member:isDead() and member:getZoneID() == player:getZoneID() then
            return member
        end
    end

    return nil
end

-----------------------------------
-- G1: one answerer between the squad mates and the bot players
-- The mates (squad.cpp, listed first in init.txt) and the bots (bots.cpp) read the same party chat line and used to know nothing of each
-- other: with a mate and a bot that both could Sneak you got two Sneaks and two "On it". A request a mate took is now marked here, and the
-- bots' own request code asks before it acts (bots.lua: xi.squad.requestTaken, xi.squad.lineTaken). If no mate can, the bots keep the line.
-----------------------------------
R.LINE_SECONDS = 6
R.lines = R.lines or {} -- [player id] = { text = 'normalised', untilT = time }

local function norm(text)
    return (tostring(text or ''):lower():gsub('[^%w]', ''))
end

function R.markLine(player, text)
    R.lines[idOf(player)] = { text = norm(text), untilT = now() + R.LINE_SECONDS }
end

function R.lineTaken(player, text)
    if not R.on(player) then
        return false
    end

    local line = R.lines[idOf(player)]
    return line ~= nil and line.untilT > now() and line.text == norm(text)
end

xi.squad.lineTaken = function(player, text)
    return R.lineTaken(player, text)
end

-- (2026-12-09, one chat pipeline: one voice per line) a request no squad mate can do may still be done by a bot of the party
-- (bots.lua reads the same line right after the mates). The mate's "I cannot" is said only when no bot took the line: the
-- bots mark a line they act on or answer (xi.squad.botTookLine), and the mate's answer waits R.BOT_WAIT_MS for that. With no
-- bot in the party the answer comes at once, as before.
R.BOT_WAIT_MS = 400
R.botLines = R.botLines or {} -- [player id] = { ['normalised line'] = until }: every line a bot took in the last R.LINE_SECONDS

function R.botTook(player, text)
    local key = idOf(player)
    local lines = R.botLines[key] or {}
    R.botLines[key] = lines
    for line, untilT in pairs(lines) do
        if untilT <= now() then
            lines[line] = nil
        end
    end

    lines[norm(text)] = now() + R.LINE_SECONDS
end

function R.botTookLine(player, text)
    local lines = R.botLines[idOf(player)]
    local untilT = lines ~= nil and lines[norm(text)] or nil
    return untilT ~= nil and untilT > now()
end

function R.partyHasBot(player)
    local ok, list = pcall(function()
        return player:getParty()
    end)

    for _, member in pairs((ok and type(list) == 'table') and list or {}) do
        local okB, bot = pcall(function()
            return BotIsBot ~= nil and BotIsBot(member:getID())
        end)

        if okB and bot then
            return true
        end
    end

    return false
end

-- reply(player, speaker): the mate's answer. speaker (optional): the member who answers; when the answer waits for the bots, it
-- is looked up again by id in the party (a mate dismissed meanwhile says nothing, and no stale handle is used)
function R.replyUnlessBot(player, text, speaker, reply)
    -- (2026-12-09, unification phase 5a) a bot that answers is that bot's voice: said at once (its handler marks the line itself)
    if text == nil or not R.partyHasBot(player) or R.isBot(speaker) then
        reply(player, speaker)
        return
    end

    local speakerId = nil
    if speaker ~= nil then
        speakerId = speaker:getID()
    end

    local ok = pcall(function()
        player:timer(R.BOT_WAIT_MS, function(p)
            if R.botTookLine(p, text) then
                return
            end

            if speakerId == nil then
                reply(p, nil)
                return
            end

            for _, member in pairs(p:getPartyWithTrusts() or {}) do
                if member:getID() == speakerId then
                    reply(p, member)
                    return
                end
            end
        end)
    end)

    if not ok then
        reply(player, speaker)
    end
end

xi.squad.botTookLine = function(player, text)
    R.botTook(player, text)
end

xi.squad.requestsOn = function(player)
    return R.on(player)
end

xi.squad.requestsMore = function(player)
    return R.more(player)
end

xi.squad.requestTaken = function(player, spellId, target)
    return R.on(player) and R.taken(player, spellId, target)
end

-- the same request is on its way for this person when any tier of the family is claimed on them
function R.takenFamily(player, unit)
    for _, tier in ipairs(unit.tiers) do
        if R.taken(player, tier.id, unit.target) then
            return true
        end
    end

    return false
end

-- squad_logic.lua hands a spell request over: the mates it asks (in order), "all", the spell, the named target (or nil = you).
-- Returns true when the request was answered here, false to let squad_logic.lua run the old loop.
function R.cast(player, askedMates, everyone, spellId, spellName, named, text)
    if not R.on(player) then
        return false
    end

    local kind = kindOf(spellId)
    if kind == '' then
        return false
    end

    -- G9: Raise goes on someone who is knocked out and on nobody else. "raise" with nobody named means the person who is down: you, else the first
    -- fallen member of the party. Before, "raise" while you stood and a friend lay dead was "nothing to cast on", and nobody was told why.
    if kind == 'dead' and named == nil and not player:isDead() then
        named = firstFallen(player)
        if named == nil then
            say(player, askedMates[1], 'noraise', {})
            R.markLine(player, text)
            return true
        end
    end

    local target = named or player

    -- G2: "all <spell>" for a spell that goes on a person (Sneak, Protect, Haste, Cure, Raise) is ONE cast on that person. Before, every mate
    -- that could cast it did, so "all protect" gave you Protect three times and three acknowledgements. "all" keeps its meaning for attack
    -- spells: every mate that can casts at the enemy.
    if everyone and kind ~= 'enemy' then
        everyone = false
    end

    -- G6: a spell that only works on its caster (Warp, Escape, Reraise, Utsusemi, Tonko) cannot be put on you. Before, "warp" was accepted (a false
    -- "On it") or answered with the misleading "nothing to cast on". One mate says what is true, once.
    if kind == 'self' and not (named ~= nil and #askedMates == 1 and askedMates[1] == named) then
        say(player, askedMates[1], 'selfonly', { spell = pretty(spellName) })
        R.markLine(player, text)
        return true
    end

    if kind ~= 'enemy' and R.taken(player, spellId, target) then
        print(string.format('[squad_requests] %s on %s is taken (a cast is on its way): the repeated line is ignored', spellName, tostring(target:getName())))
        R.markLine(player, text)
        return true
    end

    -- ask in order; one cast is enough unless "all" was said; nobody can: the most useful reason. (2026-12-09, unification phase 5a)
    -- the one executor of every request (R.request, step below): the cast, the walk in, the landing, a retry, the answer
    local opts = { text = text, noClaim = kind == 'enemy', each = everyone }
    if kind == 'self' then
        opts.only = named
    end

    R.request(player, askedMates, spellId, spellName, { target }, opts)
    return true
end

-----------------------------------
-- G4 (extra): looser words
-- "sneak please", "i need invis", "can you cure me?", "poppelle sneak", "invis" were not spells to the party chat (the whole line had to be a spell
-- name, plus "me" or a name), so they did nothing and said nothing, which looks like a broken mate. With the extras on, a line made of a request
-- word, filler words ("please", "can you", "i need"), and a target is a request. A line with any other word in it ("we should sneak past the
-- undead", "sneak attack") is conversation and goes to the old chat unchanged. The words are in squad_requests_data.lua.
-----------------------------------
local function data()
    local ok, mod = pcall(require, 'modules/custom/lua/squad_requests_data')
    if ok and type(mod) == 'table' then
        return mod
    end

    return nil
end

-- the one-word request words of the data, as a set (built again when the data module is a new table: a hot reload)
local function wordSet(d)
    if R.wordSetOf == d and R.wordSetCache ~= nil then
        return R.wordSetCache
    end

    local set = {}
    for _, fam in pairs(d.FAMILIES or {}) do
        for _, w in ipairs(fam.words or {}) do
            set[w] = true
        end
    end

    R.wordSetCache, R.wordSetOf = set, d
    return set
end

-- d (optional, the data): a word of letters with one tier digit is two words, the letters (D.SHORT_TIERED spells them out:
-- "c" is "cure") and the digit: "c4" -> "cure 4", "raise2" -> "raise 2" (2026-12-09, shorthand). Only for those letters and
-- the request words: "d2" stays the Warp II word.
function R.tokens(text, d)
    if type(text) ~= 'string' then
        return {}
    end

    local lowered = text:lower():gsub("'", ''):gsub('[^%w]+', ' ')
    local out = {}
    for word in lowered:gmatch('%S+') do
        local letters, digit = word:match('^(%a+)(%d)$')
        if
            d ~= nil and
            letters ~= nil and
            ((d.SHORT_TIERED or {})[letters] ~= nil or wordSet(d)[letters])
        then
            out[#out + 1] = (d.SHORT_TIERED or {})[letters] or letters
            out[#out + 1] = digit
        else
            out[#out + 1] = word
        end
    end

    return out
end

-- (2026-12-09, one chat pipeline) the words of a line read as a spell's own name, for squad mates (squad_logic.lua, the
-- plain spell path) and bots (bots.lua) alike: a word of D.SPELL_WORDS is the spell it stands for ("grav" -> "gravity",
-- "lulla" -> "foe lullaby"), and a tier digit is the tier's numeral, either on its own after a word ("dia 2" -> "dia ii") or
-- on a spell word ("sg2" -> "sleepga ii", "slow2" -> "slow ii"; known(word) says whether a word is a spell's name). Tier 1 is
-- the plain spell ("dia 1" -> "dia"). Every other word is kept as it is.
local numerals = { '', 'ii', 'iii', 'iv', 'v', 'vi' }

function R.spellWords(d, words, known)
    local short = (d ~= nil and d.SPELL_WORDS) or {}
    local out = {}
    local function put(word, digit)
        for w in tostring(short[word or ''] or word or ''):gmatch('%S+') do
            out[#out + 1] = w
        end

        if digit ~= nil and numerals[digit] ~= '' then
            out[#out + 1] = numerals[digit]
        end
    end

    for _, word in ipairs(words or {}) do
        local letters, digit = word:match('^(%a+)(%d)$')
        local tier = tonumber(digit or word:match('^(%d)$'))
        if
            letters ~= nil and
            numerals[tier] ~= nil and
            (short[letters] ~= nil or (known ~= nil and known(letters)))
        then
            put(letters, tier)
        elseif
            letters == nil and
            tier ~= nil and
            numerals[tier] ~= nil and
            #out > 0
        then
            put(nil, tier)
        else
            put(word)
        end
    end

    return out
end

-- phrase -> { keys = {...}, implicit = bool }, built again when the data module is a new table (a hot reload)
local function index(d)
    if R.indexOf == d and R.index ~= nil then
        return R.index
    end

    local idx = {}
    local function add(phrase, entry)
        local key = table.concat(R.tokens(phrase), ' ')
        if key ~= '' and idx[key] == nil then
            idx[key] = entry
        end
    end

    for _, key in ipairs(d.ORDER) do
        local f = d.FAMILIES[key]
        for _, w in ipairs(f.words or {}) do
            add(w, { keys = { key } })
        end

        for _, w in ipairs(f.phrases or {}) do
            add(w, { keys = { key }, implicit = true })
        end
    end

    for word, keys in pairs(d.BUNDLES or {}) do
        add(word, { keys = keys })
    end

    R.index, R.indexOf = idx, d
    return idx
end

-- env.member(word) -> a party member whose name is that word; env.mate(word) -> a squad mate with that name (both optional)
-- Returns nil when the line is not a request, else { keys, tiers, me, group, members, asked, implicit }
function R.parse(d, text, env)
    env = env or {}
    local trimmed = tostring(text or ''):match('^%s*(.-)%s*$')
    local first = trimmed:sub(1, 1)
    if trimmed == '' or first == '!' or first == '/' then
        return nil
    end

    local toks = R.tokens(trimmed, d)
    if #toks == 0 or #toks > d.MAX_WORDS then
        return nil
    end

    local intent = { keys = {}, tiers = {}, me = false, group = false, members = {}, asked = nil, implicit = true }
    local used = {}
    if #toks > 1 and env.mate ~= nil then -- a mate's name first: only she is asked
        local mate = env.mate(toks[1])
        if mate ~= nil then
            intent.asked, used[1] = mate, true
        end
    end

    local idx = index(d)
    local i = 1
    while i <= #toks do
        local took = false
        if not used[i] then
            for len = math.min(3, #toks - i + 1), 1, -1 do
                local free = true
                for j = i, i + len - 1 do
                    if used[j] then
                        free = false
                    end
                end

                local entry = free and idx[table.concat(toks, ' ', i, i + len - 1)] or nil
                if entry ~= nil then
                    for j = i, i + len - 1 do
                        used[j] = true
                    end

                    i = i + len
                    for _, key in ipairs(entry.keys) do
                        local seen = false
                        for _, k in ipairs(intent.keys) do
                            seen = seen or k == key
                        end

                        if not seen then
                            intent.keys[#intent.keys + 1] = key
                        end
                    end

                    if not entry.implicit then
                        intent.implicit = false
                    end

                    -- a tier word right after a tiered family: "cure iv", "raise 2"
                    local fam = #entry.keys == 1 and d.FAMILIES[entry.keys[1]] or nil
                    if fam ~= nil and #fam.spells > 1 and toks[i] ~= nil and not used[i] and d.TIER[toks[i]] ~= nil and d.TIER[toks[i]] <= #fam.spells then
                        intent.tiers[entry.keys[1]], used[i] = d.TIER[toks[i]], true
                        i = i + 1
                    end

                    took = true
                    break
                end
            end
        end

        if not took then
            i = i + 1
        end
    end

    if #intent.keys == 0 then
        return nil
    end

    -- who gets it, and the fillers; any other word makes the line conversation
    for k, w in ipairs(toks) do
        if not used[k] then
            if d.ME[w] then
                intent.me = true
            elseif d.GROUP[w] then
                intent.group = true
            elseif env.member ~= nil and env.member(w) ~= nil then
                intent.members[#intent.members + 1] = env.member(w)
            elseif not d.FILLER[w] then
                return nil
            end
        end
    end

    if not intent.me and not intent.group and #intent.members == 0 then
        intent.me = true
    end

    return intent
end

local function nameTokens(entity)
    local ok, name = pcall(function()
        return entity:getPacketName()
    end)

    if not ok or name == nil or name == '' then
        ok, name = pcall(function()
            return entity:getName()
        end)
    end

    return table.concat(R.tokens(ok and name or ''), ' ')
end

local function party(player)
    local ok, list = pcall(function()
        return player:getPartyWithTrusts()
    end)

    local out = {}
    for _, member in pairs(ok and list or {}) do
        out[#out + 1] = member
    end

    return out
end

local function spellIdOf(name)
    local id = type(SquadSpellIdByName) == 'function' and SquadSpellIdByName(name:lower()) or nil
    if id == nil and xi.magic ~= nil and xi.magic.spell ~= nil then
        id = xi.magic.spell[name:upper()]
    end

    return id
end

-- (2026-12-09, one chat pipeline) the line the request dispatcher read in this packet, for the bots' handler that reads the same
-- packet right after (bots.lua): took = it was a request and is done (by a mate or a bot, or answered). The squad's handler runs
-- first only while a trust is out (squad.cpp); otherwise the bots' handler runs the dispatcher itself.
R.dispatched = R.dispatched or {} -- [player id] = { text = 'normalised', untilT = time, took = bool }

function R.takeDispatched(player, text)
    local line = R.dispatched[idOf(player)]
    R.dispatched[idOf(player)] = nil
    if line ~= nil and line.untilT > now() and line.text == norm(text) then
        return line.took
    end

    return nil
end

-- squad_logic.lua asks first, when the extras are on: true = the line was a request and is done
function R.pre(player, text, hadAutoTranslate)
    local took = R.dispatch(player, text)
    R.dispatched[idOf(player)] = { text = norm(text), untilT = now() + 2, took = took }
    return took
end

-- read a line and hand its request to the best members (squad mates and bots): true = the line was a request and is done
function R.dispatch(player, text)
    if not R.more(player) then
        return false
    end

    local d = data()
    if d == nil then
        return false
    end

    local mates = R.members(player)
    if #mates == 0 then
        return false
    end

    local everyone = party(player)
    local intent = R.parse(d, text, {
        member = function(word)
            for _, member in ipairs(everyone) do
                if nameTokens(member) == word then
                    return member
                end
            end
        end,
        mate = function(word)
            for _, mate in ipairs(mates) do
                if nameTokens(mate) == word then
                    return mate
                end
            end
        end,
    })

    if intent == nil then
        local word = norm(text)
        if word ~= 'tele' and word ~= 'teleport' then
            return false
        end

        for _, member in ipairs(mates) do
            if member:getMainJob() == xi.job.WHM then
                say(player, member, 'whichtele')
                return true
            end
        end

        return false
    end

    return R.run(player, mates, intent, text, d)
end

-----------------------------------
-- G3 (extra): a group is a target
-- "sneak us", "protect everyone", "invis party", "haste all" were silent no-ops (one target only: you, or one name). With the extras on, "us",
-- "everyone", "party", "team", "all" mean every living member of the party who can take the spell (people; squad mates too for the spells
-- that are good for them). One request, one acknowledgement: the casts are spread over the mates that are free, and a mate that is still
-- casting is waited for, a second at a time, up to R.BUSY_RETRIES seconds.
-----------------------------------
R.BUSY_RETRIES = 12 -- (2026-12-09, unification phase 5a) seconds with no progress: every cast that starts or lands counts again
R.MAX_UNITS = 12 -- most casts of one request
-- (2026-12-09, unification phase 5a: from the bots' request runner, for squad mates and bots alike) a cast that did not go on its
-- recast (interrupted, refused at its start) is tried again; a spell still on a short recast is waited for, a long one (Stoneskin's)
-- is answered "not ready" at once, so it never holds a request up; the request gives up after R.MAX_STEPS seconds
R.CAST_TRIES = 3
-- (A/B on soak U, 2026-12-10: "shellra" asked 10-15 s before the bot's own Shellra recast ended was answered "not ready" and the
-- party kept the one it had; the bots' runner waited an area spell's recast out) 16 s: an area buff's recast is waited for, a
-- Stoneskin's 25 s and more is still answered at once
R.RECAST_WAIT = 16
R.MAX_STEPS = 150
-- (2026-12-09, unification phase 5a, live: "protect all" then "shell all" at once) the request each member is casting for, so a
-- later request waits its turn behind an earlier one (the bots' runner kept one line per bot) without giving up as "busy"
R.working = R.working or {} -- [member id] = req
R.MAGIC_CASTING = 30 -- (xi.action.category.MAGIC_CASTING: what getCurrentAction answers while a spell is cast)

-- (2026-11-28, Discord: "my request waits while the rules keep acting") a mate that is busy when your request comes pauses its
-- own rules (gambits_container.cpp reads SQUAD_REQ_HOLD, os.time() seconds) until the request has its cast. Renewed on every
-- retry, so it runs out by itself R.HOLD_SECS after the last one (a request that gives up never leaves the rules paused).
-- (2026-12-09, unification phase 5a) the one writer of SQUAD_REQ_HOLD, for squad mates and bots alike: a member also holds its
-- rules while its cast of the request runs, walks in or steps in, until the landing is checked (the bots' runner held a bot that
-- way: "protect all" landed on 3 of 6 when its own rules cast between the members); let go when the request is done.
R.HOLD_SECS = 3

function R.holdRules(mate)
    if mate ~= nil and type(mate.setLocalVar) == 'function' then
        mate:setLocalVar('SQUAD_REQ_HOLD', os.time() + R.HOLD_SECS)
    end
end

function R.releaseRules(mate)
    if mate ~= nil and type(mate.setLocalVar) == 'function' and mate:getLocalVar('SQUAD_REQ_HOLD') ~= 0 then
        mate:setLocalVar('SQUAD_REQ_HOLD', 0)
    end
end

local function isPlayer(entity)
    local ok, kind = pcall(function()
        return entity:getObjType()
    end)

    return ok and kind == xi.objType.PC
end

local function sameZone(a, b)
    local ok, same = pcall(function()
        return a:getZoneID() == b:getZoneID()
    end)

    return ok and same
end

local function isDown(entity)
    local ok, down = pcall(function()
        return entity:isDead()
    end)

    return ok and down == true
end

-- (2026-12-09, one chat pipeline) the members a party chat request may go to: the squad mates that may answer (squad_logic.lua
-- L.mates), then the bots of the party here and alive that may answer (not stopped with !idle). One ranking picks among them
-- all (ordered: the role the family wants, then MP, then distance, mate or bot alike). (unification phase 5a) a bot only while
-- the gambit engine runs it: the request runs through its engine (squad.cpp trySquadCast)
function R.members(player)
    local logic = rawget(_G, 'SQUAD_LOGIC')
    local out = {}
    for _, mate in ipairs((logic ~= nil and logic.mates ~= nil) and logic.mates(player) or {}) do
        out[#out + 1] = mate
    end

    local ok, list = pcall(function()
        return player:getParty()
    end)

    for _, member in pairs((ok and type(list) == 'table') and list or {}) do
        if
            R.isBot(member) and
            not isDown(member) and
            sameZone(player, member) and
            member:getGambitsEnabled() and
            R.mayAnswer(player, member)
        then
            out[#out + 1] = member
        end
    end

    return out
end

-- who a group request is about: you first, then the party in its order
local function groupTargets(player, fam)
    local out = {}
    for _, member in ipairs(party(player)) do
        local ok = sameZone(player, member) and (isPlayer(member) or fam.scope == 'all')
        if ok and fam.dead then
            ok = isPlayer(member) and isDown(member)
        elseif ok then
            ok = not isDown(member)
        end

        if ok then
            if idOf(member) == idOf(player) then
                table.insert(out, 1, member)
            else
                out[#out + 1] = member
            end
        end
    end

    return out
end

local function finish(req)
    if req.finished then
        return
    end

    req.finished = true
    -- (2026-12-09, unification phase 5a) one log line for each part of a request that was not done: who, on whom, which tier and
    -- why (busy, recast, mp, far, refused, notarget, unknown, interrupted, notlanded, range, timeout, combat, target, fee); never the
    -- chat line itself
    for _, unit in ipairs(req.units) do
        if unit.state == 'failed' or unit.state == 'lost' then
            local why = tostring(unit.why)
            local okL, left = pcall(rawget(_G, 'SquadSpellRecastLeft'), unit.mate, unit.id)
            if why == 'notready' and okL and left > 0 then
                why = string.format('recast %d s', left)
            elseif why == 'notready' then
                why = 'mp'
            end

            local okN, names = pcall(function()
                return { tostring(unit.mate and unit.mate:getName() or '-'), tostring(unit.target:getName()) }
            end)

            print(string.format('[squad_requests] not done: %s by %s on %s (%s, %d tries)', tostring(unit.spellName),
                okN and names[1] or '?', okN and names[2] or '?', why, unit.tries or 0))
        end
    end

    for id, member in pairs(req.held or {}) do
        if R.working[id] == req then
            R.working[id] = nil
        end

        R.releaseRules(member)
    end

    -- every unit that nobody could do: one line, the likeliest reason, from the mate that fits the request best
    local worst, speaker, spell, worstUnit = 'unknown', nil, nil, nil
    for _, unit in ipairs(req.units) do
        if unit.state == 'failed' and rank(unit.why) > rank(worst) then
            worst, speaker, spell, worstUnit = unit.why, unit.mate or req.asked[1], unit.spellName, unit
        elseif unit.state == 'failed' and spell == nil then
            speaker, spell = unit.mate or req.asked[1], unit.spellName
        end
    end

    if spell ~= nil and not req.acked and not req.quiet then
        -- (2026-12-09, one chat pipeline) said only when no bot of the party took the line (R.replyUnlessBot)
        R.replyUnlessBot(req.player, req.text, speaker or req.asked[1], function(p, voice)
            if worst == 'far' and worstUnit ~= nil and worstUnit.tiers[1] ~= nil then
                -- (B9) the distance and the reach, and why the mate does not walk over (a fight, the camp)
                R.sayFar(p, voice, spell, worstUnit.tiers[1].id, worstUnit.target)
            else
                report(p, voice, spell, worst)
            end
        end)
    end

    -- nothing was cast and nothing failed: say why, once (everyone has it already, nobody needs it, nobody is down)
    if not req.acked and spell == nil and req.said ~= nil then
        local voice = req.asked[1]
        say(req.player, voice, req.said.kind, req.said.facts)
    end
end

-----------------------------------
-- G8 (extra): is it needed, and who is the best one to do it
-- Cure at full health, a -na with nothing to cure and a buff that is already on all cast before, and the first mate in call order cast even when a
-- better healer or a mate with more MP was out. With the extras on: a request nobody needs is answered once ("Sunie already has Sneak", "there is
-- nothing to cure on Jon") and not cast; and the mate who casts is chosen: the job that fits the request first (a White Mage for Cure, a Red Mage for
-- Sneak), then the most MP left, then the nearest, then the order of the squad. A named mate is always the one asked.
-----------------------------------
local function effectId(name)
    return name ~= nil and xi.effect ~= nil and xi.effect[name] or nil
end

local function hasEffect(entity, name)
    local id = effectId(name)
    if id == nil then
        return false
    end

    local ok, has = pcall(function()
        return entity:hasStatusEffect(id)
    end)

    return ok and has == true
end

-- (B3a, 2026-11-25) asleep: a Cure wakes the one it lands on (cure.lua: target:wakeUp()), so a sleeping member needs it at any HP
R.SLEEP_EFFECTS = R.SLEEP_EFFECTS or { 'SLEEP_I', 'SLEEP_II', 'LULLABY' }

local function asleep(target)
    for _, name in ipairs(R.SLEEP_EFFECTS) do
        if hasEffect(target, name) then
            return true
        end
    end

    return false
end

R.asleep = asleep

-- why this person needs nothing from this family, or nil when they do
local function noNeed(d, fam, target)
    if fam.need == 'hp' then
        local ok, hpp = pcall(function()
            return target:getHPP()
        end)

        -- (B3a, 2026-11-25, "/p cure Momo" while Momo slept after the fight: "there is nothing to cure") a sleeping member is not
        -- turned down for having full HP: the Cure is what wakes them. Who gets an untargeted "cure" is unchanged (you).
        if ok and hpp ~= nil and hpp >= d.NEED_HP and not asleep(target) then
            return 'noneed'
        end
    elseif fam.need == 'status' then
        -- (2026-12-09, Discord "Squad Mate Erase": "/p erase" with Attack Down on you got "does not need Erase") Erase takes any
        -- effect with the Erasable flag, as the Rule Set condition ERASABLE does; its fixed list below missed Attack Down,
        -- Defense Down, Evasion Down and others. The list stays as the fallback when the flag cannot be read.
        if fam.erasable then
            local okFlag, has = pcall(function()
                return target:hasStatusEffectByFlag(xi.effectFlag.ERASABLE)
            end)
            if okFlag and has ~= nil then
                if has then
                    return nil
                end

                return 'noneed'
            end
        end

        for _, name in ipairs(fam.cures or {}) do
            if hasEffect(target, name) then
                return nil
            end
        end

        return 'noneed'
    elseif fam.effect ~= nil and hasEffect(target, fam.effect) then
        return 'already'
    end

    return nil
end

local function roleOf(mate, fam)
    local ok, job = pcall(function()
        return mate:getMainJob()
    end)

    for n, role in ipairs(fam.roles or {}) do
        if ok and role == job then
            return n
        end
    end

    return 9
end

-- the mates in the order they are asked for this unit
local function ordered(req, unit)
    if #req.asked == 1 or unit.fam == nil or req.d == nil then
        return req.asked -- (one spell by its name, R.request: the order it was asked in)
    end

    local fam = req.d.FAMILIES[unit.fam]
    local list = {}
    for i, mate in ipairs(req.asked) do
        local okM, mp = pcall(function()
            return mate:getMP()
        end)

        local okD, dist = pcall(function()
            return mate:checkDistance(unit.target)
        end)

        list[#list + 1] = { mate = mate, role = roleOf(mate, fam), mp = okM and mp or 0, dist = okD and dist or 0, i = i }
    end

    table.sort(list, function(a, b)
        if a.role ~= b.role then
            return a.role < b.role
        elseif a.mp ~= b.mp then
            return a.mp > b.mp
        elseif a.dist ~= b.dist then
            return a.dist < b.dist
        end

        return a.i < b.i
    end)

    local out = {}
    for _, entry in ipairs(list) do
        out[#out + 1] = entry.mate
    end

    return out
end

-----------------------------------
-- G7 (extra): the best spell she can cast
-- "cure", "protect", "haste" were the first tier even at level 75 (Cure I, Protect I). Without a tier word, every tier is asked best first and
-- the first one she has learned and can pay for is cast: a mate that cannot afford Cure IV casts Cure III. A tier word ("cure ii") is that tier only.
-----------------------------------
-- the spells of a family to ask, best first: { { id = n, name = 'cure_iv' }, ... }
local function tierList(fam, tier)
    local out = {}
    local first, last = #fam.spells, 1
    if tier ~= nil then
        first, last = tier, tier
    end

    for n = first, last, -1 do
        local name = fam.spells[n]
        local id = name ~= nil and spellIdOf(name) or nil
        if id ~= nil then
            out[#out + 1] = { id = id, name = name:lower() }
        end
    end

    return out
end

-- the members of `list` in order, every tier best first: 'cast' (and who, which tier, how: nil cast now, 'approach' / 'stepin' later),
-- 'busy' (and 'recast' when it waits for a short recast), 'lost' (a bot already said why not), or 'failed' (and why, who, which tier)
local function tryList(req, unit, list)
    local sawBusy, sawRecast, inTurn, worst, worstMate, worstTier = false, nil, false, 'unknown', nil, nil
    local recastLeft = rawget(_G, 'SquadSpellRecastLeft')
    for _, mate in ipairs(list) do
        local mateWorst, mateTier = 'unknown', nil
        -- (a character's cast is cut short when it moves: a bot stands still for a request's cast, as the bots' runner had it; its
        -- brain walks it on afterwards. A squad mate is not interrupted by moving)
        if R.isBot(mate) and type(rawget(_G, 'BotStop')) == 'function' then
            BotStop(mate:getID())
        end

        for _, tier in ipairs(unit.tiers) do
            -- (v0.3.3, G11) a bot's Teleport costs what the shout would have (bots.lua xi.bots.requestFee: it says so when you lack it)
            if
                R.isBot(mate) and
                xi.bots ~= nil and
                xi.bots.requestFee ~= nil and
                not xi.bots.requestFee(req.player, mate, tier.id, false)
            then
                return 'lost', mate
            end

            -- (claimed for this member before it tries: its own cast policy leaves the spell to it, every other engine does not cast it)
            if not unit.noClaim then
                R.claimTarget(unit.target, tier.id, mate, now() + R.HOLD_SECS + 1)
            end

            local result = SquadCastSpell(req.player, mate, tier.id, unit.named)
            if result == 'cast' or result == 'approach' or result == 'stepin' then
                if R.isBot(mate) and xi.bots ~= nil and xi.bots.requestFee ~= nil then
                    xi.bots.requestFee(req.player, mate, tier.id, true)
                end

                local how = nil
                if result ~= 'cast' then
                    how = result -- (B9 / B11) accepted; the cast comes later
                end

                return 'cast', mate, tier, how
            elseif result == 'far' then
                mateWorst = 'far' -- (B9) every tier has the same reach
                break
            elseif result == 'busy' then
                sawBusy = true
                -- (casting for another request: this one waits its turn)
                local other = R.working[idOf(mate)]
                inTurn = inTurn or (other ~= nil and other ~= req and not other.finished)
                R.holdRules(mate)
                break -- she is casting: no other tier changes that
            elseif result == 'notarget' or result == 'refused' then
                mateWorst = result -- (refused: the target does not take it; no other tier changes that)
                mateTier = tier.name -- (2026-11-28: the answer names this tier, not the best one asked for)
                break
            else
                local okL, left = pcall(recastLeft, mate, tier.id)
                if
                    result == 'notready' and
                    okL and
                    left > 0 and
                    left <= R.RECAST_WAIT and
                    (unit.recastWaits or 0) < R.RECAST_WAIT
                then
                    sawRecast = mate
                end

                if rank(result) > rank(mateWorst) then
                    mateWorst = result -- not enough MP or recasting: the next tier down may still work
                    mateTier = tier.name -- (2026-11-28: "Reraise III is not ready" when Reraise I lacked the MP: name the tier that said so)
                elseif result == 'unknown' and mateWorst == 'unknown' then
                    mateTier = tier.name -- (none known: the answer names the lowest tier, "I have not learned Reraise")
                end
            end
        end

        if rank(mateWorst) > rank(worst) or worstMate == nil then
            worst, worstMate, worstTier = mateWorst, mate, mateTier
        end
    end

    if sawBusy and inTurn then
        return 'busy', 'turn'
    elseif sawBusy then
        return 'busy'
    elseif sawRecast ~= nil then
        R.holdRules(sawRecast)
        return 'busy', 'recast'
    end

    return 'failed', worst, worstMate, nil, worstTier
end

-----------------------------------
-- G12 (extra): "sneak and invis" is one request for one caster, one after the other
-- Two lines, or one line with two words, were two separate casts that could land on two different mates, each with its own line. With the extras
-- on, a request for several spells on one person goes to ONE mate: the first spell is given to the best caster, and the next ones wait for her
-- (she is casting) instead of going to somebody else, unless she cannot cast it at all. One voice for the whole request.
-----------------------------------
local function tryUnit(req, unit)
    -- (B4) a spell for the caster herself: only that mate can do it
    if unit.only ~= nil then
        return tryList(req, unit, { unit.only })
    end

    -- (2026-12-09, unification phase 5a) a cast cut short is tried again by the member that started it first
    local first = unit.prefer
    if first == nil and req.sticky then
        first = req.speaker
    end

    if first ~= nil then
        local result, a, b, how = tryList(req, unit, { first })
        if result == 'cast' or result == 'busy' or result == 'lost' then
            return result, a, b, how
        end

        local others = {}
        for _, mate in ipairs(ordered(req, unit)) do
            if idOf(mate) ~= idOf(first) then
                others[#others + 1] = mate
            end
        end

        return tryList(req, unit, others)
    end

    return tryList(req, unit, ordered(req, unit))
end

-- (2026-12-09, unification phase 5a) one look at a unit whose cast was accepted: still casting, landed (its effect on the target;
-- a spell without one: it went on its recast), or not cast to the end (tried again, then said). true when it is done with.
local function checkCast(req, unit)
    local mate = unit.mate
    local okC, action = pcall(function()
        return mate:getCurrentAction()
    end)

    if now() < unit.checkAt or (okC and action == R.MAGIC_CASTING) then
        return false
    end

    local effect = R.landingEffect(unit.id, unit.spellName)
    local okL, landed = pcall(function()
        return effect ~= nil and unit.target:hasStatusEffect(effect)
    end)

    -- (once seen on its recast, it was cast to the end: a short recast may run out while the effect is looked for)
    local okR, left = pcall(rawget(_G, 'SquadSpellRecastLeft'), mate, unit.id)
    local completed = unit.completed or (okR and left > 0)
    unit.completed = completed
    if (okL and landed) or (effect == nil and completed) then
        unit.state = 'done'
        if unit.ackOnLand then
            report(req.player, mate, unit.spellName, 'cast')
        end

        return true
    elseif completed and unit.looks < 2 then
        unit.looks, unit.checkAt = unit.looks + 1, now() + 2 -- (cast to the end: the effect may show a moment later)
        return false
    elseif not completed and unit.tries < R.CAST_TRIES then
        print(string.format('[squad_requests] %s by %s did not go on its recast (interrupted or refused): again', unit.spellName, tostring(mate:getName())))
        unit.state, unit.prefer = 'pending', mate
        return true
    end

    unit.state, unit.why = 'lost', 'interrupted'
    if completed then
        unit.why = 'notlanded'
    end

    R.release(req.player, unit.id, unit.target)
    R.claimTarget(unit.target, unit.id, mate, 0)
    say(req.player, mate, 'failed', { spell = pretty(unit.spellName) })
    return true
end

-- (B9 / B11) one look at a unit waiting for its walk in or step in (SQUAD_DEFER_*): cast now (then checked as any cast), given up
-- (said why), or still on its way. true when it moved on.
local function checkDeferred(req, unit)
    local mate = unit.mate
    unit.deferLooks = unit.deferLooks + 1
    local okV, sid, state, why = pcall(function()
        return mate:getLocalVar('SQUAD_DEFER_SPELL'), mate:getLocalVar('SQUAD_DEFER_STATE'), mate:getLocalVar('SQUAD_DEFER_WHY')
    end)

    if okV and sid == unit.id and state == 2 then
        if not unit.noClaim then
            R.claim(req.player, unit.id, unit.target, mate) -- (the cast is on its way now: the claim lasts its cast time from here)
        end

        unit.state, unit.checkAt, unit.looks, unit.completed = 'casting', now() + castSeconds(unit.id) + 1, 0, false
        if R.landingEffect(unit.id, unit.spellName) == nil then
            report(req.player, mate, unit.spellName, 'cast')
        else
            unit.ackOnLand = true
        end

        return true
    end

    local text = nil
    if okV and sid == unit.id and state == 3 then
        text = R.WHY_TEXT[why] or 'it could not be cast'
    elseif unit.deferLooks >= R.DEFER_TRIES then
        text = 'it took too long'
    end

    if text == nil then
        return false
    end

    unit.state, unit.why = 'lost', R.DEFER_WHY[why] or 'deferred'
    if text == 'it took too long' then
        unit.why = 'timeout'
    end

    R.release(req.player, unit.id, unit.target)
    R.claimTarget(unit.target, unit.id, mate, 0)
    say(req.player, mate, 'deferfail', { spell = pretty(unit.spellName), why = text })
    return true
end

-- the request's units, a second at a time: each pending one asks its members (tryUnit), each accepted one is checked (checkCast,
-- checkDeferred). The members working on it keep their rules held and its targets claimed for them, until each is done.
local function step(req)
    local progressed, busyWait = false, false
    for _, unit in ipairs(req.units) do
        if unit.state == 'casting' then
            progressed = checkCast(req, unit) or progressed
        elseif unit.state == 'deferred' then
            progressed = checkDeferred(req, unit) or progressed
        end
    end

    for _, unit in ipairs(req.units) do
        -- (a unit tried again is never "taken": its own claim stands)
        if
            unit.state == 'pending' and
            unit.tries == 0 and
            R.takenFamily(req.player, unit)
        then
            unit.state = 'taken'
        elseif unit.state == 'pending' then
            local result, a, b, how, tierName = tryUnit(req, unit)
            if result == 'cast' then
                progressed = true
                req.speaker = req.speaker or a
                unit.state, unit.mate, unit.id, unit.spellName = 'casting', a, b.id, b.name
                unit.tries, unit.looks, unit.completed, unit.checkAt = unit.tries + 1, 0, false, now() + castSeconds(b.id) + 1
                if not unit.noClaim then
                    R.claim(req.player, unit.id, unit.target, a)
                end

                R.markLine(req.player, req.text)
                -- (one voice per line: a line a bot acts on is marked for the squad mates' own reading of it, R.replyUnlessBot)
                if R.isBot(a) and req.text ~= nil then
                    R.botTook(req.player, req.text)
                end

                -- (B4) each mate casting a spell on herself answers for her own cast, checked on her
                local answer = unit.tries == 1 and (not req.acked or unit.only ~= nil)
                if how ~= nil then
                    -- (B9 / B11) "on my way" now, then cast or not, each said (also for a later unit of the same request)
                    unit.state, unit.deferLooks = 'deferred', 0
                    req.acked = true
                    if unit.tries == 1 then
                        local who = 'you'
                        if idOf(unit.target) ~= idOf(req.player) then
                            who = tostring(unit.target:getName()):gsub('_', ' ')
                        end

                        say(req.player, a, how, { spell = pretty(unit.spellName), who = who })
                    end
                elseif answer and R.landingEffect(unit.id, unit.spellName) == nil then
                    req.acked = true
                    report(req.player, a, unit.spellName, 'cast')
                elseif answer then
                    req.acked, unit.ackOnLand = true, true
                end
            elseif result == 'busy' then
                -- (waiting behind another request, or for a recast, is no stall: R.MAX_STEPS and R.RECAST_WAIT bound them)
                busyWait = busyWait or (a ~= 'turn' and a ~= 'recast')
                if a == 'recast' then
                    unit.recastWaits = (unit.recastWaits or 0) + 1
                end
            elseif result == 'lost' then
                unit.state, unit.why, unit.mate = 'lost', 'fee', a
            else
                unit.state, unit.why, unit.mate = 'failed', a, b
                unit.spellName = tierName or unit.spellName
                if not unit.noClaim then
                    R.claimTarget(unit.target, unit.id, b, 0)
                end
            end
        end
    end

    req.steps = req.steps + 1
    if progressed then
        -- (a recast waited out while the same caster casts the other parts counts from the last cast, as a busy wait does)
        req.retries = 0
        for _, unit in ipairs(req.units) do
            unit.recastWaits = 0
        end
    elseif busyWait then
        req.retries = req.retries + 1
    end

    local active = false
    for _, unit in ipairs(req.units) do
        local giveUp = req.steps >= R.MAX_STEPS or (unit.state == 'pending' and req.retries >= R.BUSY_RETRIES)
        local working = unit.state == 'pending' or unit.state == 'casting' or unit.state == 'deferred'
        if giveUp and working and req.steps >= R.MAX_STEPS then
            unit.state, unit.why = 'failed', 'timeout'
        elseif giveUp and working then
            unit.state, unit.why = 'failed', 'busy'
        elseif unit.state == 'casting' or unit.state == 'deferred' then
            active = true
            R.holdRules(unit.mate)
            req.held[idOf(unit.mate)] = unit.mate
            R.working[idOf(unit.mate)] = req
            if not unit.noClaim then
                R.claimTarget(unit.target, unit.id, unit.mate, now() + R.HOLD_SECS + 1)
            end
        elseif unit.state == 'pending' then
            active = true
        end
    end

    -- (the caster of several spells for one person keeps its rules held between them)
    if active and req.sticky and req.speaker ~= nil then
        R.holdRules(req.speaker)
        req.held[idOf(req.speaker)] = req.speaker
    end

    if active then
        local ok = pcall(function()
            req.player:timer(1000, function()
                step(req)
            end)
        end)

        if ok then
            return
        end
    end

    finish(req)
end

-- (2026-12-09, unification phase 5a) one spell asked by its name of the members in `members` (in that order), on each target in
-- `targets` (one cast each): the executor of every request, the same as R.run's (step). opts = { text = the chat line, only = the
-- member that casts it on itself, each = every member casts it (an attack spell asked of "all"), noClaim = a spell for the enemy
-- (never claimed: asking again is a new cast), quiet = no line when nobody could }. Used by R.cast (squad_logic.lua) and by the
-- bots' reading of a line (bots.lua spellRequestWords). true when a member took it or answered it (quiet: nobody could, nothing said).
function R.request(player, members, spellId, spellName, targets, opts)
    local name = string.gsub(string.lower(tostring(spellName)), ' ', '_')
    local tiers = { { id = spellId, name = name } }
    local req = { player = player, asked = members, units = {}, text = opts.text, retries = 0, steps = 0, acked = false, held = {},
        quiet = opts.quiet }
    local casters = { opts.only }
    if opts.each then
        casters = members
    end

    for _, target in ipairs(targets) do
        for k = 1, math.max(1, #casters) do
            local named = nil
            if idOf(target) ~= idOf(player) then
                named = target
            end

            req.units[#req.units + 1] = {
                tiers = tiers, id = spellId, spellName = name, target = target, named = named, only = casters[k], state = 'pending',
                tries = 0, noClaim = opts.noClaim,
            }
        end
    end

    step(req)
    for _, unit in ipairs(req.units) do
        if unit.state ~= 'failed' and unit.state ~= 'taken' then
            return true
        end
    end

    return not req.quiet
end

-----------------------------------
-- G14 (extra): "feed us" has a path
-- "food", "eat", "feed us" did nothing: the mates ate by themselves and by !squad food, but no chat line asked. With the extras on the mates eat now,
-- by the same rules as every combat tick (a stopped mate does not, a level under 11 does not, one that is eating already does not), each in its
-- own voice; when nobody could, one mate says so.
-----------------------------------
function R.feed(player, mates, intent, text)
    local eat = xi.squad.eatNow
    if type(eat) ~= 'function' then
        return false
    end

    local who = {}
    for _, mate in ipairs(intent.asked ~= nil and { intent.asked } or mates) do
        if not R.isBot(mate) then
            who[#who + 1] = mate -- (bots eat by their own rules: bots_consumables.lua)
        end
    end

    if #who == 0 then
        return false
    end

    local ate = 0
    for _, mate in ipairs(who) do
        local before = mate:getLocalVar('SQUAD_FOOD_ID')
        pcall(eat, mate)
        if before == 0 and mate:getLocalVar('SQUAD_FOOD_ID') ~= 0 then
            ate = ate + 1
        end
    end

    R.markLine(player, text)
    if ate == 0 then
        say(player, who[1], 'fed', {})
    end

    return true
end

-- the units of a request (one per family and person) are asked together; true when there was something to do
function R.run(player, mates, intent, text, d)
    local req = { player = player, asked = intent.asked ~= nil and { intent.asked } or mates, units = {}, text = text, retries = 0, steps = 0,
        acked = false, d = d, held = {} }
    for _, key in ipairs(intent.keys) do
        local fam = d.FAMILIES[key]
        if fam.kind == 'food' then
            return R.feed(player, mates, intent, text)
        end

        local targets = {}
        local function add(entity)
            for _, t in ipairs(targets) do
                if idOf(t) == idOf(entity) then
                    return
                end
            end

            targets[#targets + 1] = entity
        end

        if intent.group then
            for _, member in ipairs(groupTargets(player, fam)) do
                add(member)
            end
        end

        if intent.me then
            add(player)
        end

        for _, member in ipairs(intent.members) do
            add(member)
        end

        local tiers = tierList(fam, intent.tiers[key])
        if fam.kind == 'own' then
            -- (B4, 2026-11-25) a spell that only lands on its caster: each mate asked (one named mate, else all of them) casts it on
            -- herself, all at once; a mate that already has it says so; naming somebody else is the self-only answer (G6)
            local others, named = false, {}
            for _, member in ipairs(intent.members) do
                local found = nil
                for _, mate in ipairs(req.asked) do
                    if idOf(mate) == idOf(member) then
                        found = mate
                    end
                end

                if found ~= nil then
                    named[#named + 1] = found -- "blink Ayame": Ayame casts it on herself
                else
                    others = true
                end
            end

            if others then
                req.said = req.said or { kind = 'selfonly', facts = { spell = fam.name } }
            elseif #tiers > 0 then
                for _, mate in ipairs(#named > 0 and named or req.asked) do
                    local facts = { who = tostring(mate:getPacketName()), spell = fam.name }
                    local why = isDown(mate) and 'skip' or noNeed(d, fam, mate)
                    if why ~= nil and why ~= 'skip' then
                        req.said = req.said or { kind = why, facts = facts }
                    elseif why == nil and #req.units < R.MAX_UNITS then
                        req.units[#req.units + 1] = {
                            fam = key, tiers = tiers, id = tiers[1].id, spellName = tiers[1].name, target = mate, named = mate, only = mate, state = 'pending',
                            tries = 0,
                        }
                    end
                end
            end
        elseif fam.kind == 'caster' then
            req.said = req.said or { kind = 'refuse', facts = { why = fam.refuse or 'I cannot do that.' } }
        elseif #tiers > 0 then
            -- "raise" with nobody named is the person who is down: you, else the first fallen member of the party
            if fam.dead and #targets == 1 and idOf(targets[1]) == idOf(player) and not isDown(player) then
                local fallen = firstFallen(player)
                if fallen == nil then
                    req.said = req.said or { kind = 'noraise', facts = {} }
                    targets = {}
                else
                    targets = { fallen }
                end
            end

            for _, target in ipairs(targets) do
                local who = idOf(target) == idOf(player) and 'you' or tostring(target:getName())
                local facts = { who = who, spell = fam.name }
                local why = nil
                if (fam.dead == true) ~= isDown(target) then
                    why = 'skip'
                    if fam.dead then
                        req.said = req.said or { kind = 'standing', facts = facts }
                    end
                else
                    why = noNeed(d, fam, target)
                    if why ~= nil then
                        req.said = req.said or { kind = why, facts = facts }
                    end
                end

                if why == nil and #req.units < R.MAX_UNITS then
                    req.units[#req.units + 1] = {
                        fam = key, tiers = tiers, id = tiers[1].id, spellName = tiers[1].name, target = target,
                        named = idOf(target) ~= idOf(player) and target or nil, state = 'pending', tries = 0,
                    }
                end
            end
        end
    end

    -- several spells for one person: one caster does them one after the other
    local people = {}
    for _, unit in ipairs(req.units) do
        people[idOf(unit.target)] = true
    end

    local count = 0
    for _ in pairs(people) do
        count = count + 1
    end

    req.sticky = #req.units > 1 and count == 1

    if #req.units == 0 then
        if req.said ~= nil and not intent.implicit then
            R.markLine(player, text)
            finish(req)
            return true
        end

        return false
    end

    step(req)
    return true
end

-----------------------------------
-- !sqreq
-----------------------------------
local function tell(player, text)
    pcall(function()
        player:printToPlayer(text)
    end)
end

function R.status(player)
    tell(player, string.format('squad requests: fixes %s, extras %s', R.on(player) and 'ON' or 'OFF (!sqreq on)', R.more(player) and 'ON (!sqreq more off turns them off)' or 'off (!sqreq more on)'))
end

function R.command(player, a, b)
    a, b = tostring(a or ''):lower(), tostring(b or ''):lower()
    if a == 'off' or a == 'on' then
        player:setCharVar('SQREQ_OFF', a == 'off' and 1 or 0)
    elseif a == 'more' and (b == 'on' or b == 'off') then
        player:setCharVar('SQREQ_MORE_OFF', b == 'off' and 1 or 0)
    elseif a ~= '' and a ~= 'status' then
        tell(player, '!sqreq | !sqreq off | !sqreq on | !sqreq more on | !sqreq more off')
    end

    R.status(player)
end

if xi.module ~= nil and xi.module.registerCommand ~= nil then
    xi.module.registerCommand('sqreq', {
        cmdprops = { permission = 0, parameters = 'ss' },
        onTrigger = function(player, a, b)
            R.command(player, a, b)
        end,
    })
end

return R
