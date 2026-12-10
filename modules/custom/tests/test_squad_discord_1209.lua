-- Discord reports 2026-12-09, the Lua side, from the real files (no server, nothing is written):
--   D1 "Squad puller link setting": avoidlinks counts only monsters that can link with the target (its link party)
--   D2 "Squad Mate Erase": /p erase takes any Erasable effect (Attack Down was missing); "you does not" -> "You do not"
--   D3 "smn elementals unlearnable by squad": a spirit pact is recognised and answered, and kept
--   D4 "Rest healing recovery issues": a rest tick keeps the old floor and grows per tick, with HPHEAL / MPHEAL / Clear Mind
--   luajit test_squad_discord_1209.lua <server root>
local ROOT = assert(arg[1], 'usage: test_squad_discord_1209.lua <server root>')
local LUA = ROOT .. '/modules/custom/lua'
local passed, failed = 0, 0
local function check(c, l) if c then passed = passed + 1 else failed = failed + 1; io.write('FAIL: ', l, '\n') end end
local function section(n) io.write('\n== ', n, '\n') end
local function readAll(p) local f = assert(io.open(p, 'rb')); local s = f:read('*a'); f:close(); return s end
local loadChunk = loadstring or load
local LOG = {}
local realPrint = print
print = function(...) LOG[#LOG + 1] = table.concat({ ... }, '\t') end

-- a block of squad.lua from the line that starts with `from` to the first "\nend\n" after the line that starts with `last`
local squadSrc = readAll(LUA .. '/squad.lua')
local function block(from, last)
    local a = assert(squadSrc:find(from, 1, true), from)
    local b = assert(squadSrc:find(last or from, a, true), last)
    local c = assert(squadSrc:find('\nend\n', b, true))
    return squadSrc:sub(a, c + 4)
end

-- ================================================================= D1
section('D1: avoidlinks counts only monsters of the target\'s link party')
do
    SQUAD_CAMPX = {}
    assert(loadChunk(block('function SQUAD_CAMPX.linkIds(', 'function SQUAD_CAMPX.neighbours('), '=squad.lua linkIds'))()
    local function mob(id, party)
        return { getID = function() return id end, getParty = function() return party end }
    end
    local tonberryMate = mob(11)
    local tonberry = mob(10, nil)
    tonberry.getParty = function() return { tonberry, tonberryMate } end
    local pool = { { id = 10, x = 0, z = 0 }, { id = 11, x = 30, z = 0 }, { id = 20, x = 5, z = 0 } } -- 20: a Hover Tank close by
    check(SQUAD_CAMPX.neighbours(pool, tonberry, { x = 0, z = 0 }, 10) == 0,
        'a monster of another kind 5 yalms away (it does not link) is no neighbour')
    pool[2].x = 8
    check(SQUAD_CAMPX.neighbours(pool, tonberry, { x = 0, z = 0 }, 10) == 1, 'one of its link party 8 yalms away is')
    local alone = mob(30)
    alone.getParty = function() return { alone } end
    check(SQUAD_CAMPX.neighbours({ { id = 30, x = 0, z = 0 }, { id = 10, x = 2, z = 0 } }, alone, { x = 0, z = 0 }, 10) == 0,
        'a monster that links with nothing has no neighbours')
    local unknown = mob(40)
    unknown.getParty = function() error('no binding') end
    check(SQUAD_CAMPX.neighbours({ { id = 40, x = 0, z = 0 }, { id = 10, x = 2, z = 0 } }, unknown, { x = 0, z = 0 }, 10) == 1,
        'the party cannot be read: any monster counts, as before')
end

-- ================================================================= D2
section('D2: /p erase')
do
    local ids = { ERASE = 143, CURE = 1 }
    xi = { objType = { PC = 1, TRUST = 2 }, squad = {}, effectFlag = { ERASABLE = 1 },
           effect = { SLEEP_I = 2, SLEEP_II = 19, LULLABY = 193, POISON = 3 }, magic = { spell = ids } }
    package.preload['modules/module_utils'] = function() return true end
    package.preload['modules/custom/lua/squad_requests_data'] = function() return dofile(LUA .. '/squad_requests_data.lua') end
    GetSpell = function() return { getCastTime = function() return 1000 end } end
    SquadSpellIdByName = function(name) return ids[string.upper(name)] end
    SquadSpellKind = function() return 'party' end
    local CASTS = {}
    SquadCastSpell = function(player, mate, id, named)
        CASTS[#CASTS + 1] = { mate = mate.name, id = id, target = named and named.name or 'player' }
        return 'cast'
    end
    local function entity(name, objType, job, withFlag)
        local e = { name = name, effects = {}, erasable = false, vars = {}, said = {} }
        function e:getName() return self.name end
        function e:getPacketName() return self.name end
        function e:getID() return #self.name * 1000 + string.byte(self.name, 1) end
        function e:getObjType() return objType end
        function e:getMainJob() return job or 1 end
        function e:getMP() return 100 end
        function e:checkDistance() return 3 end
        function e:getZoneID() return 116 end
        function e:isDead() return false end
        function e:getHPP() return 100 end
        function e:hasStatusEffect(id) return self.effects[id] == true end
        if withFlag ~= false then
            function e:hasStatusEffectByFlag(flag) return flag == 1 and self.erasable end
        end
        function e:getLocalVar(k) return self.vars[k] or 0 end
        function e:getCharVar(k) return self.vars[k] or 0 end
        function e:timer() end
        function e:printToPlayer(text, _, who) self.said[#self.said + 1] = (who and (who .. ': ') or '') .. text end
        return e
    end
    local player, whm
    local function world(withFlag)
        player = entity('Tester', 1, 1, withFlag)
        whm = entity('Shiva', 2, 3)
        CASTS = {}
        if SQUAD_REQ then SQUAD_REQ.claims, SQUAD_REQ.lines = {}, {} end
        local party = { player, whm }
        function player:getPartyWithTrusts() return party end
        SQUAD_LOGIC = { mates = function() return { whm } end }
    end
    world()
    assert(loadfile(LUA .. '/squad_requests.lua'))()
    local R = SQUAD_REQ
    -- (Shiva knows Erase)

    world()
    player.erasable = true -- Attack Down: Erasable, not in the old list
    R.pre(player, 'erase', false)
    check(#CASTS == 1 and CASTS[1].id == ids.ERASE, 'Attack Down on you (an Erasable effect outside the old list): Erase is cast')

    world()
    R.pre(player, 'erase', false)
    local line = player.said[#player.said] or ''
    check(#CASTS == 0, 'nothing Erasable on you: no Erase')
    check(not line:find('you does', 1, true) and not line:find('you has', 1, true),
        'and the answer reads right for you: ' .. line)
    check(line:find('^Shiva: You') ~= nil or line:find('on you', 1, true) ~= nil, 'a line that starts with you starts with a capital: ' .. line)

    world(false)
    player.effects[xi.effect.POISON] = true
    R.pre(player, 'erase', false)
    check(#CASTS == 1, 'no flag binding: the old list still works (Poison)')
end

-- ================================================================= D3
section('D3: a spirit pact traded to the squad')
do
    local said = {}
    local taken = 0
    SquadScrollSpell = function(itemId)
        if itemId == 4896 then return { spell = 288, name = 'fire_spirit', level = 1, highest = 1 } end
        if itemId == 4609 + 143 - 1 then return { spell = 143, name = 'erase', level = 32, highest = 32 } end
        return nil
    end
    prettySpellName = function(n) return (n:gsub('_', ' '):gsub('^%l', string.upper)) end
    squadScrollsOn = function() return true end
    GetSquadUnlocks = function() return {} end
    UnlockSquadItem = function() end
    SQUAD_SPELL_KEY = 100000
    assert(loadChunk(block('function squadLearnScroll('), '=squad.lua squadLearnScroll'))()
    local owner = { getID = function() return 1 end }
    local dealt = squadLearnScroll(owner, function(t) said[#said + 1] = t end, 4896, function() taken = taken + 1; return true end)
    check(dealt == true and taken == 0, 'the Fire Spirit pact is dealt with here and kept (nothing taken)')
    check(said[1] ~= nil and said[1]:find('only the avatars', 1, true) ~= nil, 'and the answer says why: ' .. tostring(said[1]))
    local cpp = readAll(ROOT .. '/modules/custom/cpp/squad.cpp')
    check(cpp:find('find("spirit_pact")', 1, true) ~= nil, 'squad.cpp squadScrollSpell recognises the spirit pacts')
end

-- ================================================================= D4
section('D4: a rest tick')
do
    xi = { mod = { HPHEAL = 1, MPHEAL = 2, CLEAR_MIND = 3 } }
    local chunk = 'local REST_HP_PERCENT, REST_MP_PERCENT = 10, 10\n' .. block('SQUAD_REST = SQUAD_REST or {}', 'function SQUAD_REST.amounts(')
    assert(loadChunk(chunk, '=squad.lua SQUAD_REST'))()
    local function mate(lvl, maxHp, maxMp, mods)
        return { getMainLvl = function() return lvl end, getMaxHP = function() return maxHp end, getMaxMP = function() return maxMp end,
                 getMod = function(_, id) return (mods or {})[id] or 0 end }
    end
    local m = mate(30, 600, 300)
    local hp1, mp1 = SQUAD_REST.amounts(m, 1)
    check(hp1 == 60 and mp1 == 30, 'the first tick: the old amount (10 % of the max, at least a player of that level): ' .. hp1 .. '/' .. mp1)
    local hp5, mp5 = SQUAD_REST.amounts(m, 5)
    check(hp5 == hp1 + 4 and mp5 == mp1 + 4, 'it grows by 1 a tick, as a player\'s rest does: ' .. hp5 .. '/' .. mp5)
    local low = mate(5, 60, 20)
    local hpL, mpL = SQUAD_REST.amounts(low, 1)
    check(hpL == 15 and mpL == 14, 'a low level mate: never less than a player of its level: ' .. hpL .. '/' .. mpL)
    local fed = mate(30, 600, 300, { [1] = 3, [2] = 6, [3] = 2 })
    local hpF, mpF = SQUAD_REST.amounts(fed, 3)
    check(hpF == 60 + 2 + 3, 'HPHEAL (food, gear) comes on top: ' .. hpF)
    check(mpF == 30 + 2 * 3 + 6, 'MPHEAL comes on top and Clear Mind makes the growth faster: ' .. mpF)
    check(squadSrc:find("SQUAD_REST.amounts(mob, ticks)", 1, true) ~= nil, 'resting in a fight (F18) uses the same amounts')
end

print = realPrint
io.write(string.format('\n%d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
