-- (2026-12-09, one chat pipeline for squad mates and bots) the shared pieces of party chat requests, through the real
-- squad_requests.lua and squad_requests_data.lua with stand-ins for the entities. No server, no database.
--   luajit test_party_chat_pipeline.lua <server root>
local LUA = string.format('%s/modules/custom/lua', assert(arg[1], 'usage: test_party_chat_pipeline.lua <server root>'))

local passed, failed = 0, 0
local function check(c, label)
    if c then
        passed = passed + 1
    else
        failed = failed + 1
        io.write('FAIL: ', label, '\n')
    end
end

print = function()
end

xi = { objType = { PC = 1, TRUST = 2, MOB = 3 }, squad = {}, effect = {}, magic = { spell = {} } }
package.preload['modules/module_utils'] = function()
    return true
end

package.preload['modules/custom/lua/squad_requests_data'] = function()
    return dofile(string.format('%s/squad_requests_data.lua', LUA))
end

assert(loadfile(string.format('%s/squad_requests.lua', LUA)))()
local R = SQUAD_REQ
local d = require('modules/custom/lua/squad_requests_data')

-----------------------------------
-- 1. spell shorthand and tier digits (R.spellWords), read the same by squad mates and bots
-----------------------------------
local SPELLS = { gravity = true, sleepga = true, slow = true, dia = true, bio = true, stun = true }
local function known(word)
    return SPELLS[word] == true
end

local function read(text)
    local words = {}
    for w in text:gmatch('%S+') do
        words[#words + 1] = w
    end

    return table.concat(R.spellWords(d, words, known), ' ')
end

check(read('grav') == 'gravity', '"grav": Gravity')
check(read('sg') == 'sleepga', '"sg": Sleepga')
check(read('sg2') == 'sleepga ii', '"sg2": Sleepga II')
check(read('sg 2') == 'sleepga ii', '"sg 2": Sleepga II')
check(read('lulla') == 'foe lullaby', '"lulla": Foe Lullaby')
check(read('horde') == 'horde lullaby', '"horde": Horde Lullaby')
check(read('slow2') == 'slow ii', '"slow2": Slow II (a spell name with a tier digit)')
check(read('dia 2') == 'dia ii', '"dia 2": Dia II')
check(read('bio2') == 'bio ii', '"bio2": Bio II')
check(read('dia 1') == 'dia', '"dia 1": Dia (tier 1 is the plain spell)')
check(read('stun') == 'stun', '"stun": as before')
check(read('c4') == 'c4', '"c4" is left to the family parser (a lone "c" is no spell word)')
check(read('sp1') == 'sp1', '"sp1" stays a two-hour word')
check(read('2hr') == '2hr', '"2hr" stays a two-hour word')
check(read('pro4') == 'pro4', '"pro4": no buff shorthand')
check(read('slow9') == 'slow9', '"slow9": no such tier, left as it is')
check(R.parse(d, 'grav', {}) == nil, '"grav" is no family word: the plain spell path reads it (as "sneak attack" stays out)')

-----------------------------------
-- 2. one list of two-hour words
-----------------------------------
for _, w in ipairs({ '2hr', 'two_hour', '2hour', 'sp_ability', 'sp', 'sp1', '1hr', 'twohour' }) do
    check(d.TWO_HOUR[w] == true, string.format('two-hour word "%s"', w))
end

check(d.TWO_HOUR.provoke == nil, 'an ability name is no two-hour word')

-----------------------------------
-- 3. the monster a request for the enemy goes on: your battle target, else the caster's, else your <t>. (2026-12-09, unification
-- phase 5a) one rule in C++ for squad mates and bots, spells and abilities alike (squad.cpp requestFoe; R.foe is gone)
-----------------------------------
local f = assert(io.open(string.format('%s/../cpp/squad.cpp', LUA), 'rb'))
local squadCpp = f:read('*a')
f:close()
local foeSrc = squadCpp:match('auto requestFoe%(CCharEntity%* PChar, CBattleEntity%* PMember%) %-> CBattleEntity%*(.-)\n}') or ''
local yours = foeSrc:find('PChar->GetBattleTarget()', 1, true)
local casters = foeSrc:find('PMember->GetBattleTarget()', 1, true)
local seen = foeSrc:find('PChar->GetEntity(PChar->m_TargID, TYPE_MOB)', 1, true)
check(yours ~= nil and casters ~= nil and seen ~= nil and yours < casters and casters < seen,
    'your battle target first, then the caster\'s, then the monster you have targeted')
check(foeSrc:find('PSeen->objtype == TYPE_MOB && !PSeen->isDead()', 1, true) ~= nil, 'a party member or a dead monster you target is no target')
local _, uses = squadCpp:gsub('= requestFoe%(PChar, PMember%)', '')
check(uses == 2, 'spells and abilities aim with it (trySquadCast, trySquadAbility)')
check(R.foe == nil, 'no second copy in Lua')

local function body(target, cursor)
    return
    {
        getTarget = function()
            return target
        end,

        getCursorTarget = function()
            return cursor
        end,

        getObjType = function()
            return xi.objType.PC
        end,

        isAlive = function()
            return true
        end,
    }
end

-----------------------------------
-- 4. one voice per line: a mate's "I cannot" waits for the bots (R.replyUnlessBot); a mate's ability marks the line
-----------------------------------
local timers = {}
local function speaker(id, name)
    local e = body(nil, nil)
    e.getID = function()
        return id
    end

    e.getName = function()
        return name
    end

    e.getCharVar = function()
        return 0
    end

    e.timer = function(self, ms, fn)
        timers[#timers + 1] = function()
            fn(self)
        end
    end

    return e
end

BotIsBot = function(id)
    return id >= 21000000
end

local bot = speaker(21000001, 'Belan')
local alone = speaker(10, 'Sunie')
alone.getParty = function()
    return { alone }
end

local withBot = speaker(11, 'Lina')
withBot.getParty = function()
    return { withBot, bot }
end

local said = 0
R.replyUnlessBot(alone, 'cure 4', nil, function()
    said = said + 1
end)

check(said == 1 and #timers == 0, 'no bot in the party: the mate answers at once, as before')

said = 0
R.replyUnlessBot(withBot, 'cure 4', nil, function()
    said = said + 1
end)

check(said == 0 and #timers == 1, 'a bot in the party: the answer waits for the bots')
timers[1]()
check(said == 1, 'no bot took the line: the mate answers')

said, timers = 0, {}
R.replyUnlessBot(withBot, 'haste', nil, function()
    said = said + 1
end)

R.botTook(withBot, 'haste')
timers[1]()
check(said == 0, 'a bot took the line: the mate stays quiet (one voice)')

-- (2026-12-09 review) two lines within the wait: a bot took the first, the second is somebody else's. Each line is kept on its own
said, timers = 0, {}
R.replyUnlessBot(withBot, 'refresh', nil, function()
    said = said + 1
end)

R.botTook(withBot, 'refresh')
R.botTook(withBot, 'regen')
timers[1]()
check(said == 0, 'a bot took "refresh", then another line: the mate still stays quiet for "refresh"')
check(R.botTookLine(withBot, 'refresh') and R.botTookLine(withBot, 'regen') and not R.botTookLine(withBot, 'blink'),
    'every line a bot took is kept, not only the last one')

-- (2026-12-09 review) the speaker is looked up again by id when the answer comes: one dismissed meanwhile says nothing
local sunie = speaker(7, 'Ayame')
local party = { withBot, bot, sunie }
withBot.getPartyWithTrusts = function()
    return party
end

local voice = nil
said, timers = 0, {}
R.replyUnlessBot(withBot, 'stoneskin', sunie, function(p, v)
    said, voice = said + 1, v
end)

timers[1]()
check(said == 1 and voice == sunie, 'the speaker still here answers (found again by id)')
said, timers, party = 0, {}, { withBot, bot }
R.replyUnlessBot(withBot, 'aquaveil', sunie, function()
    said = said + 1
end)

timers[1]()
check(said == 0, 'a speaker dismissed during the wait says nothing (no stale handle)')

-- squad_logic.lua: an ability a mate uses marks the line
xi.job = { SMN = 15 }
SquadAbilityIdByName = function(name)
    return name == 'provoke' and 35 or nil
end

SquadAbilityName = function()
    return 'Provoke'
end

local tryResult = 'cast'
SquadTryAbility = function()
    return tryResult
end

local reports = 0
xi.squad.onAbilityCommand = function()
    reports = reports + 1
end

assert(loadfile(string.format('%s/squad_logic.lua', LUA)))()
local L = SQUAD_LOGIC
local mate = speaker(5, 'Ayame')
L.abilityChat(withBot, { mate }, false, 'provoke', 'provoke')
check(R.lineTaken(withBot, 'provoke') and reports == 1, '"provoke" used by a mate: the line is marked, no bot provokes as well')

tryResult, reports, timers = 'notready', 0, {}
R.botTook(withBot, 'provoke now')
L.abilityChat(withBot, { mate }, false, 'provoke', 'provoke now')
for _, fn in ipairs(timers) do
    fn()
end

check(reports == 0, 'a mate that cannot provoke stays quiet when a bot took the line')

tryResult, reports, timers = 'notready', 0, {}
L.abilityChat(alone, { mate }, false, 'provoke', 'provoke')
check(reports == 1, 'no bot in the party: a mate that cannot provoke says so at once, as before')

io.write(string.format('test_party_chat_pipeline: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
