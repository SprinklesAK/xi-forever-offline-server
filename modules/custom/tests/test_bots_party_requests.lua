-- (2026-12-09, one chat pipeline for squad mates and bots) what a bot player in your party does with a party chat request:
-- the request part of bots.lua (REQUEST_FILLER up to xi.bots.squadOrder) run with the real squad_requests.lua and squad_logic.lua,
-- the real spell and ability enums and stand-ins for the server (entities on a line, timers on a clock pumped by hand). No server.
-- (2026-12-09, unification phase 5a) a bot's request runs through the one executor of squad mates and bots (squad_requests.lua
-- R.request / step: SquadCastSpell, the walk in and step in reported on SQUAD_DEFER_*, the landing, a retry, the answers). The
-- stand-in for squad.cpp trySquadCast below plays the C++ part for a bot: what it knows, the enemy it aims at (requestFoe), the walk
-- in (gambits::stepin::Approach), a recast, a cast that never goes on its recast (interrupted).
--   luajit test_bots_party_requests.lua <server root>
local ROOT = assert(arg[1], 'usage: test_bots_party_requests.lua <server root>')
local LUA = string.format('%s/modules/custom/lua', ROOT)

local passed, failed = 0, 0
local function check(c, label)
    if c then
        passed = passed + 1
    else
        failed = failed + 1
        io.write('FAIL: ', label, '\n')
    end
end

local function readAll(path)
    local f = assert(io.open(path, 'rb'))
    local s = f:read('*a')
    f:close()
    return s
end

print = function()
end

xi =
{
    objType = { PC = 1, NPC = 2, MOB = 3, PET = 4, TRUST = 5 },
    squad = {}, bots = {}, effect = { PROTECT = 40, HASTE = 33, STONESKIN = 37 },
    recast = { MAGIC = 1, ABILITY = 2 }, animation = { NONE = 0, HEALING = 33 },
}
dofile(string.format('%s/scripts/enum/magic.lua', ROOT))
dofile(string.format('%s/scripts/enum/job_ability.lua', ROOT))
package.preload['modules/module_utils'] = function()
    return true
end

package.preload['modules/custom/lua/squad_requests_data'] = function()
    return dofile(string.format('%s/squad_requests_data.lua', LUA))
end

package.preload['modules/custom/lua/squad_ja_jobs_data'] = function()
    return dofile(string.format('%s/squad_ja_jobs_data.lua', LUA))
end

-----------------------------------
-- the world: entities on a line (x), timers on a clock run by pump()
-----------------------------------
local timers, casts, abilities, follows, said = {}, {}, {}, {}, {}
local castingNow, recastLeft, interruptNext = {}, {}, {}
local byId = {}
local clockMs = 1000000
local function seconds()
    return math.floor(clockMs / 1000)
end

os.time = seconds

local function entity(id, name, kind, x)
    local e = { id = id, name = name, kind = kind, x = x, hp = 100, alive = true, vars = {}, charVars = {}, spells = {}, mp = 500,
                job = 3, sjob = 5, lvl = 75, slvl = 37, effects = {} }
    function e:getID() return self.id end
    function e:getName() return self.name end
    function e:getPacketName() return self.name end
    function e:getObjType() return self.kind end
    function e:getZoneID() return 100 end
    function e:isAlive() return self.alive end
    function e:isDead() return not self.alive end
    function e:getHPP() return self.hp end
    function e:checkDistance(o) return math.abs(self.x - o.x) end
    function e:getTarget() return self.target end
    function e:getCursorTarget() return self.cursor end
    function e:isEngaged() return self.target ~= nil end
    function e:hasSpell(s) return self.spells[s] == true end
    function e:getMainJob() return self.job end
    function e:getSubJob() return self.sjob end
    function e:getMainLvl() return self.lvl end
    function e:getSubLvl() return self.slvl end
    function e:getMP() return self.mp end
    function e:getAnimation() return 0 end
    function e:getGambitsEnabled()
        return self.id >= 21000000
    end

    -- (casting for two seconds after its cast started)
    function e:getCurrentAction()
        if clockMs < (castingNow[self.id] or 0) then
            return 30
        end

        return 0
    end
    function e:hasStatusEffect(effect) return self.effects[effect] == true end
    function e:setLocalVar(k, v) self.vars[k] = v end
    function e:getLocalVar(k) return self.vars[k] or 0 end
    function e:getCharVar(k) return self.charVars[k] or 0 end
    function e:timer(ms, fn)
        timers[#timers + 1] = { at = clockMs + ms, fn = fn, who = self }
    end

    byId[id] = e
    return e
end

local player = entity(1, 'Sunie', xi.objType.PC, 0)
local belan = entity(21000001, 'Belan', xi.objType.PC, 3)
local kaya = entity(21000002, 'Kaya', xi.objType.PC, 5)
local momo = entity(2, 'Momo', xi.objType.PC, 6)
local crab = entity(500, 'Crab', xi.objType.MOB, 12)
local party = { player, belan, kaya, momo }
for _, e in ipairs(party) do
    function e:getParty() return party end
    function e:getPartyWithTrusts() return party end
end

-- the timers in the order they fall due; the clock moves to each
local function pump()
    for _ = 1, 600 do
        local first = nil
        for k, t in ipairs(timers) do
            if first == nil or t.at < timers[first].at then
                first = k
            end
        end

        if first == nil then
            return
        end

        local t = table.remove(timers, first)
        clockMs = math.max(clockMs, t.at)
        t.fn(t.who)
    end
end

BotIsBot = function(id)
    return id >= 21000000
end

BotFollow = function(id, target, distance)
    follows[#follows + 1] = { by = byId[id], to = target }
end

BotStop = function() end
BotHeal = function() end
BotAttack = function() end
BotAttackOff = function() end
GetPlayerByID = function(id)
    return byId[id]
end

GetSpell = function(id)
    return
    {
        getLevel = function() return 1 end,
        getMPCost = function() return 10 end,
        getSpellFamily = function() return 0 end,
        getRadius = function() return 10 end,
        getCastTime = function() return 2000 end,
    }
end

GetAbility = function(id)
    return { getRecastID = function() return id end }
end

local S = xi.magic.spell
local ENEMY = { [S.DIA] = true, [S.DIA_II] = true, [S.GRAVITY] = true, [S.SLEEPGA] = true, [S.SLEEPGA_II] = true }
local SELF = { [S.STONESKIN] = true, [S.BLINK] = true, [S.UTSUSEMI_ICHI] = true }
local effectOf = { [S.PROTECT] = xi.effect.PROTECT, [S.HASTE] = xi.effect.HASTE, [S.STONESKIN] = xi.effect.STONESKIN }
SquadSpellKind = function(id)
    if ENEMY[id] then
        return 'enemy'
    elseif SELF[id] then
        return 'self'
    elseif id == S.RAISE or id == S.RAISE_II then
        return 'dead'
    end

    return 'party'
end

SquadSpellOnCaster = function(id)
    return SELF[id] == true
end

-- (recastLeft: when each recast ends, in clock milliseconds)
SquadSpellRecastLeft = function(member, spellId)
    local ends = recastLeft[string.format('%d:%d', member:getID(), spellId)] or 0
    return math.max(0, math.ceil((ends - clockMs) / 1000))
end

local function live(mob)
    if mob ~= nil and mob:getObjType() == xi.objType.MOB and mob:isAlive() then
        return mob
    end

    return nil
end

-- squad.cpp trySquadCast for a bot (its engine's host): the spell known, the target (requestFoe for the enemy), MP and recast, the
-- walk in out of reach (the outcome on SQUAD_DEFER_*), then the cast; it lands (or, interrupted, never goes on its recast)
local function startCast(m, spellId, target)
    casts[#casts + 1] = { by = m, spell = spellId, on = target }
    castingNow[m.id] = clockMs + 2000
    if interruptNext[m.id] then
        interruptNext[m.id] = nil
        return
    end

    recastLeft[string.format('%d:%d', m.id, spellId)] = clockMs + 5000
    if effectOf[spellId] then
        target.effects[effectOf[spellId]] = true
    end
end

local function botCast(p, m, spellId, named)
    if not m.spells[spellId] then
        return 'unknown'
    end

    local kind = SquadSpellKind(spellId)
    local target = p
    if kind == 'enemy' then
        target = live(p.target) or live(m.target) or live(p.cursor)
    elseif named ~= nil then
        if named ~= m and kind == 'self' then
            return 'notarget'
        end

        target = named
    end

    if target == nil or target:isDead() ~= (kind == 'dead') then
        return 'notarget'
    end

    if m.mp < 10 or SquadSpellRecastLeft(m, spellId) > 0 then
        return 'notready'
    end

    -- (casting, or walking in for another spell: busy, asked again in a second)
    if clockMs < (castingNow[m.id] or 0) or m.approaching then
        return 'busy'
    end

    if kind ~= 'enemy' and target ~= m and m:checkDistance(target) > 21 then
        if m:checkDistance(target) > 41 then
            return 'far'
        end

        -- (gambits::stepin::Approach: bots.lua walks it, then the host casts)
        m.vars.SQUAD_DEFER_SPELL, m.vars.SQUAD_DEFER_STATE, m.approaching = spellId, 1, true
        follows[#follows + 1] = { by = m, to = target }
        m:timer(3000, function()
            m.x, m.approaching = target.x + 2, nil
            startCast(m, spellId, target)
            m.vars.SQUAD_DEFER_STATE = 2
        end)

        return 'approach'
    end

    startCast(m, spellId, target)
    return 'cast'
end

SquadCastSpell = botCast

-- squad.cpp trySquadAbility for a bot: the enemy aimed as for a spell, its recast
SquadAbilityIdByName = function(name)
    return xi.jobAbility[string.upper(name)]
end

SquadAbilityName = function(id)
    return nil
end

SquadTwoHourAbilityId = function(m)
    return ({ [1] = xi.jobAbility.MIGHTY_STRIKES, [3] = xi.jobAbility.BENEDICTION, [6] = xi.jobAbility.PERFECT_DODGE })[m:getMainJob()]
end

local abilityRecast = {}
SquadTryAbility = function(p, m, id)
    if abilityRecast[string.format('%d:%d', m.id, id)] then
        return 'notready'
    end

    local target = m
    if id == xi.jobAbility.PROVOKE then
        target = live(p.target) or live(m.target) or live(p.cursor)
        if target == nil then
            return 'notarget'
        end
    end

    abilities[#abilities + 1] = { by = m, id = id, on = target }
    return 'cast'
end

SquadUseAbility = SquadTryAbility

assert(loadfile(string.format('%s/squad_requests.lua', LUA)))()
assert(loadfile(string.format('%s/squad_logic.lua', LUA)))()
local R = SQUAD_REQ

-- (squad.lua onAbilityCommand: a bot answers in its own words, R.BOT_ABILITY)
xi.squad.onAbilityCommand = function(p, m, name, result)
    said[#said + 1] = { by = m, text = R.BOT_ABILITY[result] }
end

-- the request part of bots.lua
local src = readAll(string.format('%s/bots.lua', LUA))
local a = assert(src:find('local REQUEST_FILLER = ', 1, true))
local b = assert(src:find('\nxi.bots.squadOrder = function', a, true))
local chunk = string.format('local state, teleOk, tele, talk, MELEE_STOP = {}, false, nil, nil, 1.5\nlocal chat = ...\n%s\nreturn spellRequest, abilityRequest',
    src:sub(a, b))
local spellRequest, abilityRequest = assert((loadstring or load)(chunk, '=bots.lua requests'))(function(bot, kind, text)
    said[#said + 1] = { by = bot, text = text }
end)

local function reset()
    timers, casts, abilities, follows, said = {}, {}, {}, {}, {}
    castingNow, recastLeft, interruptNext, abilityRecast = {}, {}, {}, {}
    clockMs = clockMs + 600000
    player.target, player.cursor, belan.target, kaya.target = nil, nil, nil, nil
    belan.x, kaya.x = 3, 5
    momo.alive = true
    player.charVars = {}
    for _, e in ipairs(party) do
        e.effects, e.vars = {}, {}
    end
end

local function castsOf(spellId)
    local n = 0
    for _, c in ipairs(casts) do
        if c.spell == spellId then
            n = n + 1
        end
    end

    return n
end

-- what the bots know
belan.spells = { [S.DIA] = true, [S.DIA_II] = true, [S.GRAVITY] = true, [S.SLEEPGA] = true, [S.SLEEPGA_II] = true, [S.PROTECT] = true,
                 [S.STONESKIN] = true, [S.HASTE] = true, [S.RAISE] = true }
kaya.spells = { [S.STONESKIN] = true, [S.PROTECT] = true }

-----------------------------------
-- step 1: a spell for the enemy goes on the monster, aimed as the squad mates aim it
-----------------------------------
reset()
player.target = crab
check(spellRequest(player, 'dia') == true, '"dia" is a request')
pump()
check(#casts == 1 and casts[1].spell == S.DIA and casts[1].on == crab, '"dia": Dia on your battle target, not on you')

reset()
belan.target = crab
spellRequest(player, 'grav')
pump()
check(#casts == 1 and casts[1].spell == S.GRAVITY and casts[1].on == crab, '"grav": Gravity on the bot\'s battle target')

-- (2026-12-09, live test) the cast never goes on its recast (refused after it started, or interrupted): it is cast again, it does
-- not count as done
reset()
belan.target = crab
interruptNext[belan.id] = true
spellRequest(player, 'grav')
pump()
check(#casts == 2 and casts[2].spell == S.GRAVITY and casts[2].on == crab, '"grav" cut short once: cast again')

reset()
player.cursor = crab
spellRequest(player, 'sg2')
pump()
check(#casts == 1 and casts[1].spell == S.SLEEPGA_II and casts[1].on == crab, '"sg2": Sleepga II on the monster you target (<t>)')

reset()
spellRequest(player, 'dia 2')
pump()
check(#casts == 0, '"dia 2" with no monster anywhere: no cast at you')

reset()
player.target = crab
belan.job = 1 -- (a WAR with Provoke)
check(abilityRequest(player, 'provoke') == true, '"provoke" is an ability request')
check(#abilities == 1 and abilities[1].id == xi.jobAbility.PROVOKE and abilities[1].on == crab,
    '"provoke" while you fight and the bot does not: on your battle target')
-- (2026-12-09, live test) Provoke still on its recast: the bot says it is not ready (squad.lua onAbilityCommand, R.BOT_ABILITY)
reset()
player.target = crab
abilityRecast[string.format('%d:%d', belan:getID(), xi.jobAbility.PROVOKE)] = true
check(abilityRequest(player, 'provoke') == true, '"provoke" on its recast is still answered')
pump()
check(#abilities == 0 and #said == 1 and said[1].by == belan and said[1].text == 'not ready yet', '"provoke" on its recast: the bot says it is not ready')
reset()
player.target = crab
check(abilityRequest(player, 'berserk') == true and abilities[1].on == belan, '"berserk": on the bot itself')
belan.job = 3

-----------------------------------
-- step 2: the bot reads a line as the squad mates do
-----------------------------------
reset()
check(spellRequest(player, 'protect is overrated') == false, '"protect is overrated" is conversation, not a request')
pump()
check(#casts == 0, '"protect is overrated": nothing cast')

reset()
check(spellRequest(player, 'protect momo please') == true, '"protect momo please": a request')
pump()
check(#casts >= 1 and casts[1].on == momo, '"protect momo please": on Momo')

reset()
check(spellRequest(player, 'sneak attack') == false, '"sneak attack" is no spell request')
belan.job = 6 -- (a THF)
check(abilityRequest(player, 'sneak attack') == true and abilities[1].id == xi.jobAbility.SNEAK_ATTACK, '"sneak attack": the ability')
belan.job = 3

reset()
spellRequest(player, 'belan stoneskin')
pump()
check(#casts == 1 and casts[1].by == belan and casts[1].spell == S.STONESKIN and casts[1].on == belan,
    '"Belan stoneskin": Belan casts it on itself')

reset()
spellRequest(player, 'stoneskin')
pump()
local onSelf = 0
for _, c in ipairs(casts) do
    if c.spell == S.STONESKIN and c.on == c.by then
        onSelf = onSelf + 1
    end
end

check(onSelf == 2, '"stoneskin": every bot that knows it casts it on itself')

-- (2026-12-09, live test: a Stoneskin asked 25 s before its recast ended kept the bot, and every request behind it, waiting) a long
-- recast is answered "not ready" at once; a request after it is not held up
reset()
recastLeft[string.format('%d:%d', belan.id, S.STONESKIN)] = clockMs + 25000
spellRequest(player, 'belan stoneskin')
spellRequest(player, 'belan haste')
pump()
local notReady = false
for _, line in ipairs(said) do
    notReady = notReady or (line.by == belan and line.text:find('not ready', 1, true) ~= nil)
end

check(castsOf(S.STONESKIN) == 0 and notReady, 'Stoneskin 25 s from its recast: "not ready" at once')
check(castsOf(S.HASTE) == 1, '... and the Haste asked next is cast')

-- a short recast is waited out, then cast
reset()
recastLeft[string.format('%d:%d', belan.id, S.HASTE)] = clockMs + 3000
spellRequest(player, 'belan haste')
pump()
check(castsOf(S.HASTE) == 1, 'Haste 3 s from its recast: waited out, then cast')

reset()
belan.x = 35
spellRequest(player, 'haste')
pump()
check(#casts == 1 and casts[1].on == player and #follows >= 1, 'a bot 35 yalms away walks in (the squad mates\' walk in), then casts')

reset()
belan.x, kaya.x = 35, 40
spellRequest(player, 'protect all')
pump()
local covered = {}
for _, c in ipairs(casts) do
    covered[c.on] = true
end

check(covered[player] and covered[momo] and covered[kaya] and covered[belan], '"protect all" from 35 yalms: everyone, not one Protect on you')

-- (2026-12-09, live matrix: "protect all" then "shell all" at once) a request asked while the bot casts for another waits its turn,
-- it does not give up as busy
reset()
spellRequest(player, 'belan protect all')
spellRequest(player, 'belan haste all')
pump()
check(castsOf(S.PROTECT) == 4 and castsOf(S.HASTE) == 4, string.format('two group requests to one bot back to back: both done (%d Protect, %d Haste)',
    castsOf(S.PROTECT), castsOf(S.HASTE)))

reset()
player.charVars.SQREQ_OFF = 1
momo.alive = false
spellRequest(player, 'raise')
pump()
check(#casts == 1 and casts[1].spell == S.RAISE and casts[1].on == momo, '"raise" with !sqreq off: on the fallen member, not on you')
momo.alive = true

reset()
belan.job = 3
for _, line in ipairs({ 'two hour', '2hour', 'sp ability', '2hr', 'sp' }) do
    abilities = {}
    check(abilityRequest(player, line) == true and abilities[1] ~= nil and abilities[1].id == xi.jobAbility.BENEDICTION,
        string.format('"%s": the two-hour ability', line))
end

-----------------------------------
-- step 3: one answer per line
-----------------------------------
reset()
player.target = crab
R.markLine(player, 'dia')
xi.bots.partyOrder(player, 'dia')
pump()
check(#casts == 0, 'a line a squad mate took is not taken by a bot as well')

reset()
xi.bots.partyOrder(player, 'haste')
pump()
check(#casts == 1 and R.botTookLine(player, 'haste'), 'a line a bot acts on is marked for the squad mates (their "I cannot" stays unsaid)')

reset()
xi.bots.partyOrder(player, 'refresh')
pump()
check(#casts == 0 and not R.botTookLine(player, 'refresh'), 'a line no bot can take is not marked: a mate may answer it')

reset()
local ayame = entity(3, 'Ayame', xi.objType.TRUST, 2)
party[#party + 1] = ayame
xi.bots.partyOrder(player, 'ayame haste')
pump()
check(#casts == 0, '"Ayame haste" asks the squad mate Ayame: no bot casts Haste on her')
xi.bots.partyOrder(player, 'haste ayame')
pump()
check(#casts == 1 and casts[1].on == ayame, '"haste Ayame": a bot may haste the mate')

-----------------------------------
-- step 4: one ranking and one executor for squad mates and bots (squad_requests.lua R.dispatch, step)
-----------------------------------
local mateCasts, mateReports = {}, {}
SquadCastSpell = function(p, mate, spellId, named)
    if mate ~= ayame then
        return botCast(p, mate, spellId, named)
    end

    mateCasts[#mateCasts + 1] = { by = mate, spell = spellId, on = named or p }
    recastLeft[string.format('%d:%d', mate.id, spellId)] = clockMs + 5000
    if effectOf[spellId] then
        (named or p).effects[effectOf[spellId]] = true
    end

    return 'cast'
end

xi.squad.onSpellCommand = function(p, mate, spellName, result)
    mateReports[#mateReports + 1] = { by = mate, result = result }
end

local mateList = { ayame }
SQUAD_LOGIC.mates = function()
    return mateList
end

ayame.spells = { [S.HASTE] = true, [S.CURE_IV] = true }

local function reset4()
    reset()
    mateCasts, mateReports = {}, {}
    belan.mp, kaya.mp, ayame.mp = 500, 500, 500
    player.hp = 100
end

reset4()
ayame.job, belan.job = 5, 3 -- (Haste: a Red Mage fits best, then a White Mage)
check(R.pre(player, 'haste', false) == true, '"haste" is a request the dispatcher takes')
pump()
check(#mateCasts == 1 and mateCasts[1].by == ayame and #casts == 0, 'the Red Mage mate fits Haste best: she casts it, no bot does')
xi.bots.partyOrder(player, 'haste')
pump()
check(#casts == 0, 'the bots\' handler of the same packet does not take the line a second time')

reset4()
ayame.job, belan.job = 3, 5
R.pre(player, 'haste', false)
check(player.vars.GAMBIT_CLAIM_BY == belan:getID() and player.vars.GAMBIT_CLAIM_UNTIL > seconds(),
    'the bot\'s cast is claimed on the target for every other gambit engine')
check(belan.vars.SQUAD_REQ_HOLD > seconds(), 'the bot\'s own rules wait while its cast of the request runs (SQUAD_REQ_HOLD)')
pump()
check(#mateCasts == 0 and #casts == 1 and casts[1].by == belan and casts[1].spell == S.HASTE,
    'the Red Mage bot fits Haste best: the bot casts it (one ranking, mate or bot alike)')
check(belan.vars.SQUAD_REQ_HOLD == 0, '... and they run again once its cast landed')

reset4()
ayame.job, belan.job = 5, 5
belan.mp, ayame.mp = 100, 400
R.pre(player, 'haste', false)
pump()
check(#mateCasts == 1 and #casts == 0, 'the same role: the one with more MP casts (the mate)')
check(player.vars.GAMBIT_CLAIM_BY == ayame:getID(), 'a mate\'s cast is claimed for the gambit engines too (GAMBIT_CLAIM_*)')

reset4()
belan.mp, ayame.mp = 400, 100
R.pre(player, 'haste', false)
pump()
check(#mateCasts == 0 and #casts == 1 and casts[1].by == belan, 'the same role: the bot with more MP casts')

reset4()
ayame.job, belan.job = 5, 3
player.hp = 50
belan.spells[S.CURE_IV] = true
R.pre(player, 'cure', false)
pump()
check(#mateCasts == 0 and #casts == 1 and casts[1].spell == S.CURE_IV, '"cure": the White Mage bot over the Red Mage mate, its best tier')
belan.spells[S.CURE_IV] = nil

-- (2026-12-09 review, R10) "protect all" answered by one bot: every member it has not reached yet stays claimed for it until it
-- gets there (no other engine casts Protect on them meanwhile)
reset4()
mateList = {}
R.pre(player, 'protect all', false)
local claimed = 0
for _, m in ipairs({ player, momo, kaya }) do
    if
        m.vars.GAMBIT_CLAIM_BY == belan:getID() and
        m.vars.GAMBIT_CLAIM_UNTIL > seconds()
    then
        claimed = claimed + 1
    end
end

check(claimed == 3, '"protect all" by one bot: the members it has not reached yet are claimed for it')
pump()
check(castsOf(S.PROTECT) >= 4, '"protect all" by one bot: every member gets Protect')

reset4()
R.pre(player, 'refresh', false)
pump()
local spoke = nil
for _, line in ipairs(said) do
    spoke = spoke or line.by
end

check(#casts == 0 and spoke ~= nil and BotIsBot(spoke:getID()), 'a request nobody can do: one bot answers why (it was silent)')
mateList = { ayame }

reset4()
ayame.job, belan.job = 5, 3
check(spellRequest(player, 'belan haste') == true, '"Belan haste" with no squad mate read first: the bots\' handler runs the dispatcher')
pump()
check(#mateCasts == 0 and #casts == 1 and casts[1].by == belan, '"Belan haste": the bot named casts it, whatever the ranking')

-- one landing table: the spell's name, else its family (xi.magic.spellFamily)
local realGetSpell = GetSpell
GetSpell = function(id)
    local spell = realGetSpell(id)
    spell.getSpellFamily = function()
        return id == S.PROTECTRA_II and xi.magic.spellFamily.PROTECTRA or 0
    end

    return spell
end

check(R.landingEffect(S.PROTECTRA_II) == xi.effect.PROTECT, 'Protectra II proves itself by Protect (its family)')
check(R.landingEffect(S.HASTE, 'haste') == xi.effect.HASTE, 'Haste by its name')
check(R.landingEffect(S.CURE) == nil, 'Cure leaves no effect to look for')
GetSpell = realGetSpell

-- (unification phase 5a) the bots' own request runner is gone: one executor
for _, name in ipairs({ 'requestRun', 'requestArea', 'requestDispatch', 'claimForRequest', 'requestCanCast', 'xi.bots.requestUnit' }) do
    check(src:find(name, 1, true) == nil, string.format('bots.lua has no %s any more', name))
end

local squadSrc = readAll(string.format('%s/squad.lua', LUA))
check(squadSrc:find('requests.BOT_ABILITY[final]', 1, true) ~= nil, 'squad.lua onAbilityCommand answers for a bot in its own words')

-----------------------------------
-- (2026-12-09 review) "attack" / "stop" in party chat to the bots are the bots' own order (BOTS_ATTACK_*): the squad mates follow
-- only !squad attack (SQUAD_ATTACK_*), so a chat line never sends them in, and "stop" never ends a !squad attack
-----------------------------------
reset()
crab.getTargID = function()
    return 77
end

player.cursor = crab
player.vars.SQUAD_ATTACK_TARGET = 0
xi.bots.partyOrder(player, 'attack')
pump()
check(player.vars.BOTS_ATTACK_TARGET == 77 and player.vars.SQUAD_ATTACK_TARGET == 0,
    '"attack": the bots order is set, the squad mates order is not')
player.vars.SQUAD_ATTACK_TARGET = 55
xi.bots.partyOrder(player, 'stop')
pump()
check(player.vars.BOTS_ATTACK_TARGET == 0 and player.vars.SQUAD_ATTACK_TARGET == 55, '"stop": the bots order ends, !squad attack stands')
-- (xi.bots.squadOrder, the !squad stop handler, lies after the part of bots.lua loaded here: read in its source)
local squadOrderSrc = src:match('xi%.bots%.squadOrder = function.-\nend') or ''
check(squadOrderSrc:find("player:setLocalVar('BOTS_ATTACK_TARGET', 0)", 1, true) ~= nil, '!squad stop ends the bots chat order too')

io.write(string.format('test_bots_party_requests: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
