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
-- 3. the monster a request for the enemy goes on (R.foe): your battle target, else the caster's, else your <t>
-----------------------------------
local function mob(name, alive)
    return
    {
        name = name,
        getObjType = function()
            return xi.objType.MOB
        end,

        isAlive = function()
            return alive ~= false
        end,
    }
end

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

local crab, bat, bee = mob('crab'), mob('bat'), mob('bee')
local friend = body(nil, nil)
check(R.foe(body(crab, bee), body(bat)) == crab, 'your battle target first')
check(R.foe(body(nil, bee), body(bat)) == bat, 'then the caster\'s battle target')
check(R.foe(body(nil, bee), body(nil)) == bee, 'then the monster you have targeted')
check(R.foe(body(nil, friend), body(nil)) == nil, 'a party member you have targeted is no enemy')
check(R.foe(body(mob('dead', false), nil), body(nil)) == nil, 'a dead monster is no target')
check(R.foe(body(nil, nil), body(nil)) == nil, 'nothing to aim at: nil')

io.write(string.format('test_party_chat_pipeline: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
