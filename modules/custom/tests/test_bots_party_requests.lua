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
    function e:hasRecast() return false end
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

BotCast = function(id, spellId, target)
    casts[#casts + 1] = { by = byId[id], spell = spellId, on = target }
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

xi.bots.isCasting = function() return false end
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

io.write(string.format('test_bots_party_requests: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
