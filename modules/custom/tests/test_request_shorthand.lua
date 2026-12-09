-- (2026-12-09) party chat shorthand (FFXI party slang) through the real squad_requests.lua parser and its data: the letters
-- with a tier digit ("c4", "r2", "cg3", "rr2", and "cure4"), "cg" / "curaga", "rr", "zzz" (cure me: wakes), "na" (the -na
-- for what ails you). What must NOT be a request: a lone "c", buff shorthand ("pro4"), a word of chat after a request.
-- Squad mates and bots read the same parser (squad_requests.lua R.dispatch), so this covers both. No server, no database.
--   luajit test_request_shorthand.lua <server root>
local LUA = string.format('%s/modules/custom/lua', assert(arg[1], 'usage: test_request_shorthand.lua <server root>'))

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

xi = { objType = { PC = 1, TRUST = 2 }, squad = {}, effect = {}, magic = { spell = {} } }
package.preload['modules/module_utils'] = function()
    return true
end

package.preload['modules/custom/lua/squad_requests_data'] = function()
    return dofile(string.format('%s/squad_requests_data.lua', LUA))
end

assert(loadfile(string.format('%s/squad_requests.lua', LUA)))()
local R = SQUAD_REQ
local d = require('modules/custom/lua/squad_requests_data')
local momo = { name = 'Momo' }
local env =
{
    member = function(word)
        return word == 'momo' and momo or nil
    end,
}

local function parse(text)
    return R.parse(d, text, env)
end

local function keys(intent)
    return intent and table.concat(intent.keys, ',') or 'nil'
end

local i = parse('c4')
check(keys(i) == 'cure' and i.tiers.cure == 4 and i.me, '"c4": Cure IV on you')
i = parse('cure4')
check(keys(i) == 'cure' and i.tiers.cure == 4, '"cure4": Cure IV')
i = parse('c 3')
check(i == nil, 'a lone "c" is no request word, also with a tier after it ("c 3")')
check(parse('c') == nil, 'a lone "c" is no request')
i = parse('r2 momo')
check(keys(i) == 'raise' and i.tiers.raise == 2 and #i.members == 1 and i.members[1] == momo, '"r2 momo": Raise II on Momo')
i = parse('rr')
check(keys(i) == 'reraise', '"rr": Reraise')
i = parse('rr2')
check(keys(i) == 'reraise' and i.tiers.reraise == 2, '"rr2": Reraise II')
i = parse('cg3 all')
check(keys(i) == 'curaga' and i.tiers.curaga == 3 and i.group, '"cg3 all": Curaga III for everyone')
i = parse('cg')
check(keys(i) == 'curaga', '"cg": Curaga')
i = parse('zzz')
check(keys(i) == 'cure' and i.me and i.implicit, '"zzz": a Cure on you (wakes you)')
i = parse('na')
check(i ~= nil and #i.keys == 7 and i.keys[1] == 'poisona' and i.keys[7] == 'cursna', '"na": every -na, each only for a status it cures')
i = parse('snk')
check(keys(i) == 'sneak', '"snk": Sneak (as before)')
i = parse('d2')
check(keys(i) == 'warp', '"d2": Warp II (as before)')
check(parse('pro4') == nil, '"pro4": buff shorthand is not added')
check(parse('c4 is great') == nil, '"c4 is great": a word of chat makes the line conversation')
check(parse('cure 4') ~= nil and parse('cure 4').tiers.cure == 4, '"cure 4": as before')

-- "tele" alone: a White Mage of the party asks which teleport (through the dispatcher); without one the line stays chat
xi.job = { WHM = 3, WAR = 1 }
local said = {}
local player =
{
    getPartyWithTrusts = function()
        return {}
    end,

    printToPlayer = function(_, text, _, who)
        said[#said + 1] = { text = text, who = who }
    end,
}
local function member(name, job)
    return
    {
        getMainJob = function()
            return job
        end,

        getPacketName = function()
            return name
        end,

        getObjType = function()
            return xi.objType.TRUST
        end,
    }
end

local party = { member('Wara', xi.job.WAR), member('Wima', xi.job.WHM) }
R.more = function()
    return true
end

R.members = function()
    return party
end

check(R.dispatch(player, 'tele') == true and #said == 1 and said[1].who == 'Wima' and said[1].text:find('Holla') ~= nil,
    '"tele": the White Mage asks which teleport')
check(R.dispatch(player, 'Teleport!') == true and #said == 2, '"Teleport!": asks too')
party = { member('Wara', xi.job.WAR) }
check(R.dispatch(player, 'tele') == false and #said == 2, '"tele" with no White Mage: left as chat')

io.write(string.format('test_request_shorthand: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
