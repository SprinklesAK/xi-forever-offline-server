-- (2026-12-09, one chat pipeline for squad mates and bots) what a bot player in your party does with a party chat request:
-- the request part of bots.lua (REQUEST_FILLER up to xi.bots.squadOrder) run with the real squad_requests.lua parser, the
-- real spell and ability enums and stand-ins for the server (entities on a line, timers pumped by hand). No server.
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

assert(loadfile(string.format('%s/squad_requests.lua', LUA)))()

-----------------------------------
-- the world: entities on a line (x), timers run by pump()
-----------------------------------
local timers, casts, abilities, follows, said = {}, {}, {}, {}, {}
local castingNow, recastOnce = {}, {}
local byId = {}
local clock = 1000
os.time = function()
    return clock
end

local function entity(id, name, kind, x)
    local e = { id = id, name = name, kind = kind, x = x, hp = 100, alive = true, vars = {}, charVars = {}, spells = {}, mp = 500,
                job = 3, sjob = 5, lvl = 75, slvl = 37 }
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
    -- (a spell cast to the end is on its recast once: the runner's check after the cast reads it)
    function e:hasRecast(kind, spellId)
        local key = string.format('%d:%d', self:getID(), spellId or 0)
        local recast = recastOnce[key] == true
        recastOnce[key] = nil
        return recast
    end
    function e:hasStatusEffect() return false end
    function e:setLocalVar(k, v) self.vars[k] = v end
    function e:getLocalVar(k) return self.vars[k] or 0 end
    function e:getCharVar(k) return self.charVars[k] or 0 end
    function e:timer(ms, fn)
        timers[#timers + 1] = { fn = fn, who = self }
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

local function pump()
    for _ = 1, 400 do
        local t = table.remove(timers, 1)
        if t == nil then
            return
        end

        t.fn(t.who)
    end
end

BotIsBot = function(id)
    return id >= 21000000
end

-- (a cast sent starts and ends: the runner sees the bot casting once, then the spell on its recast once, as on the server)
BotCast = function(id, spellId, target)
    casts[#casts + 1] = { by = byId[id], spell = spellId, on = target }
    castingNow[id] = true
    recastOnce[string.format('%d:%d', id, spellId)] = true
    return true
end

BotAbility = function(id, abilityId, target)
    abilities[#abilities + 1] = { by = byId[id], id = abilityId, on = target }
    return true
end

BotFollow = function(id, target, distance)
    follows[#follows + 1] = { by = byId[id], to = target }
    local bot = byId[id]
    if math.abs(bot.x - target.x) > distance then
        bot.x = target.x + (bot.x > target.x and distance or -distance)
    end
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

xi.bots.isCasting = function(bot)
    local casting = castingNow[bot:getID()] == true
    castingNow[bot:getID()] = nil
    return casting
end
xi.bots.partyMember = function(playerId, memberId)
    for _, m in ipairs(party) do
        if m:getID() == memberId then
            return m
        end
    end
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
    clock = clock + 600
    player.target, player.cursor, belan.target, kaya.target = nil, nil, nil, nil
    belan.x, kaya.x = 3, 5
    momo.alive = true
    player.charVars = {}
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

-- (2026-12-09, live test) the server refuses the first cast (the bot is still busy after its own spell): it never starts, and
-- the bot sends it again instead of calling the request done
reset()
belan.target = crab
local refuseFirst = true
local realCast = BotCast
BotCast = function(id, spellId, target)
    if refuseFirst then
        refuseFirst = false
        casts[#casts + 1] = { by = byId[id], spell = spellId, on = target }
        return true
    end

    return realCast(id, spellId, target)
end
spellRequest(player, 'grav')
pump()
BotCast = realCast
check(#casts == 2 and casts[2].spell == S.GRAVITY and casts[2].on == crab, '"grav" refused once by the server: sent again')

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
crab.x = 40
spellRequest(player, 'dia')
pump()
check(#casts == 1 and casts[1].on == crab and casts[1].by:checkDistance(crab) <= 18, 'a monster 37 yalms away: the bot walks in, then casts')
crab.x = 12

reset()
player.target = crab
belan.job = 1 -- (a WAR with Provoke)
check(abilityRequest(player, 'provoke') == true, '"provoke" is an ability request')
check(#abilities == 1 and abilities[1].id == xi.jobAbility.PROVOKE and abilities[1].on == crab,
    '"provoke" while you fight and the bot does not: on your battle target')
-- (2026-12-09, live test) Provoke still on its recast: the bot says it is not ready (before, only a mate that cannot use it
-- answered)
reset()
player.target = crab
recastOnce[string.format('%d:%d', belan:getID(), xi.jobAbility.PROVOKE)] = true
check(abilityRequest(player, 'provoke') == true, '"provoke" on its recast is still answered')
pump()
check(#abilities == 0 and #said == 1 and said[1].by == belan and said[1].text == 'not ready yet', '"provoke" on its recast: the bot says it is not ready')
reset()
player.target = crab
check(abilityRequest(player, 'berserk') == true and abilities[1].on == crab, '"berserk": the monster is passed, BotAbility puts it on the bot')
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

reset()
belan.x = 35
spellRequest(player, 'haste')
pump()
check(#casts == 1 and casts[1].on == player and #follows >= 1, 'a bot 35 yalms away walks in through the runner, then casts')

reset()
belan.x, kaya.x = 35, 40
spellRequest(player, 'protect all')
pump()
local covered = {}
for _, c in ipairs(casts) do
    covered[c.on] = true
end

check(covered[player] and covered[momo] and covered[kaya], '"protect all" from 35 yalms: everyone, not one Protect on you')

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
local R = SQUAD_REQ
reset()
player.target = crab
R.markLine(player, 'dia')
xi.bots.partyOrder(player, 'dia')
pump()
check(#casts == 0, 'a line a squad mate took is not taken by a bot as well')

reset()
clock = clock + 60
xi.bots.partyOrder(player, 'haste')
pump()
check(#casts == 1 and R.botTookLine(player, 'haste'), 'a line a bot acts on is marked for the squad mates (their "I cannot" stays unsaid)')

reset()
clock = clock + 60
xi.bots.partyOrder(player, 'refresh')
pump()
check(#casts == 0 and not R.botTookLine(player, 'refresh'), 'a line no bot can take is not marked: a mate may answer it')

reset()
clock = clock + 60
local ayame = entity(3, 'Ayame', xi.objType.TRUST, 2)
party[#party + 1] = ayame
xi.bots.partyOrder(player, 'ayame haste')
pump()
check(#casts == 0, '"Ayame haste" asks the squad mate Ayame: no bot casts Haste on her')
xi.bots.partyOrder(player, 'haste ayame')
pump()
check(#casts == 1 and casts[1].on == ayame, '"haste Ayame": a bot may haste the mate')

-----------------------------------
-- step 4: one ranking and one dispatch for squad mates and bots (squad_requests.lua R.dispatch hands a bot its part through
-- xi.bots.requestUnit)
-----------------------------------
local mateCasts, mateReports = {}, {}
SquadCastSpell = function(p, mate, spellId, named)
    mateCasts[#mateCasts + 1] = { by = mate, spell = spellId, on = named or p }
    return 'cast'
end

xi.squad.onSpellCommand = function(p, mate, spellName, result)
    mateReports[#mateReports + 1] = { by = mate, result = result }
end

local mateList = { ayame }
SQUAD_LOGIC = { mates = function()
    return mateList
end }
ayame.spells = { [S.HASTE] = true, [S.CURE_IV] = true }

local function reset4()
    reset()
    clock = clock + 60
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
pump()
check(#mateCasts == 0 and #casts == 1 and casts[1].by == belan and casts[1].spell == S.HASTE,
    'the Red Mage bot fits Haste best: the bot casts it (one ranking, mate or bot alike)')
check(player.vars.GAMBIT_CLAIM_BY == belan:getID(), 'the bot\'s cast is claimed on the target for every other gambit engine')
-- (2026-12-09 review) the bot's run owns that claim (bots.lua claimForRequest, 20 s for one member): the dispatcher no longer
-- writes its own few seconds over it
check(player.vars.GAMBIT_CLAIM_UNTIL >= clock + 20, "the bot's own claim stands, not shortened to the cast time by the dispatcher")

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

reset4()
mateList = {}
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
