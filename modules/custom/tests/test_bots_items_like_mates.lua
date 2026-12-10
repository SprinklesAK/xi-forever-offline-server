-- (2026-12-08) bots use items like squad mates: HP potions and ethers only through a "Use item" rule (no automatic use);
-- juices when MP is low and no Refresh is on, in a fight or out of it; food in a fight (bots_party.lua P.upkeep).
-- (2026-12-09, behaviour library) juices and medicines are the squad mates' own ticks (squad_juice.lua, squad_meds.lua through
-- bots_party.lua P.memberTick), from the bot's own bag (squad_members.lua): medicines in or out of a fight, the one made for
-- the status first, Echo Drops only for a caster. The real bots_party.lua, squad_juice.lua, squad_meds.lua,
-- squad_members.lua and bots_consumables.lua are loaded with stand-ins for the engine.
--   luajit test_bots_items_like_mates.lua <server root>
local server = assert(arg[1], 'usage: test_bots_items_like_mates.lua <server root>')
local lua = string.format('%s/modules/custom/lua', server)
package.path = string.format('%s/?.lua;%s', server, package.path)
local passed, failed = 0, 0
local function check(c, l)
    if c then
        passed = passed + 1
    else
        failed = failed + 1
        io.write('FAIL: ', l, '\n')
    end
end

local clock = 100000
os.time = function()
    return clock
end

GetSystemTime = function()
    return clock
end

print = function()
end

dofile(string.format('%s/scripts/globals/gambits.lua', server))
xi = rawget(_G, 'xi') or {}
xi.objType = { PC = 1, MOB = 2, TRUST = 4 }
xi.squad = { profileFor = function()
    return {}
end }

xi.job = { WAR = 1, WHM = 3, BLM = 4, RDM = 5, SCH = 20, PUP = 18, SMN = 15 }
xi.inv = { INVENTORY = 0 }
xi.effect = { FOOD = 251, REFRESH = 43, SILENCE = 6, POISON = 3 }
xi.msg = { channel = { SYSTEM_3 = 29 } }
xi.animation = { HEALING = 33 }

local potion, ether, orange, melon, echo, food, antidote, remedy = 4112, 4128, 4422, 4424, 4151, 4266, 4148, 4155

BotIsBot = function(id)
    return id >= 1000
end

-- the party leader the bots play for (their GAMBIT_LEADER): the "*uses X* (n left)" lines go to it
local said = {}
local leader = { getPartyWithTrusts = function()
    return {}
end }
function leader:getObjType()
    return xi.objType.PC
end

function leader:getID()
    return 1
end

function leader:printToPlayer(text, channel, name)
    said[#said + 1] = { text = text, name = name }
end

GetPlayerByID = function(id)
    if id == 1 then
        return leader
    end

    return _G.bots[id]
end

-- BotUseItem: the item the bot uses, taken out of its bag (interrupted: the packet went out, the item stays)
local used = {}
local interrupted = false
BotUseItem = function(id, container, slot)
    local bot = assert(_G.bots[id])
    local item = bot.bag[slot]
    if not interrupted then
        table.remove(bot.bag, slot)
    end

    used[#used + 1] = item
    return true
end

-- the entities' timers (members.whenUsed looks at the bag again a moment later): run by turn()
local timers = {}

_G.bots = {}
local function entity(t)
    local e = { id = t.id, job = t.job or xi.job.BLM, bag = t.bag or {}, hpp = t.hpp or 100, mpp = t.mpp or 100,
        maxMp = t.maxMp or 300, engaged = t.engaged ~= false, effects = t.effects or {}, vars = { GAMBIT_LEADER = 1 } }
    function e:getID()
        return self.id
    end

    function e:getObjType()
        return xi.objType.PC
    end

    function e:getPacketName()
        return 'Bot'
    end

    function e:getSubJob()
        return 0
    end

    function e:getMainLvl()
        return 50
    end

    function e:getAnimation()
        return 0
    end

    function e:getGambitsEnabled()
        return true
    end

    function e:getMP()
        return math.floor(self.maxMp * self.mpp / 100)
    end

    function e:getZoneID()
        return 100
    end

    function e:getMainJob()
        return self.job
    end

    function e:isAlive()
        return true
    end

    function e:isEngaged()
        return self.engaged
    end

    function e:getHPP()
        return self.hpp
    end

    function e:getMPP()
        return self.mpp
    end

    function e:getMaxMP()
        return self.maxMp
    end

    function e:hasStatusEffect(effect)
        return self.effects[effect] == true
    end

    function e:getLocalVar(k)
        return self.vars[k] or 0
    end

    function e:setLocalVar(k, v)
        self.vars[k] = v
    end

    function e:getFreeSlotsCount()
        return 80 - #self.bag
    end

    function e:getPet()
        return nil
    end

    function e:timer(ms, fn)
        timers[#timers + 1] = function()
            fn(self)
        end
    end

    function e:getItems()
        local list = {}
        for i, id in ipairs(self.bag) do
            list[#list + 1] = { getID = function()
                return id
            end, getSlotID = function()
                return i
            end, getQuantity = function()
                return 1
            end }
        end

        return list
    end

    _G.bots[e.id] = e
    return e
end

package.preload['modules/custom/lua/squad_bags'] = function()
    return {}
end

package.preload['modules/custom/lua/squad_jobs'] = function()
    return dofile(string.format('%s/squad_jobs.lua', lua))
end

package.preload['modules/custom/lua/squad_rulesets'] = function()
    error('not needed')
end

local P = dofile(string.format('%s/bots_party.lua', lua))

-- one think on a fresh state, a little later each time: the mates' ticks (juices, medicines), then the bot's own upkeep (food)
local function turn(bot, st)
    clock = clock + 10
    used = {}
    st = st or {}
    P.memberTick(bot, st)
    P.upkeep(bot, st)
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do
        fn()
    end

    return used[1]
end

-- 1. HP potions and ethers: never on their own, however low, with no healer in the party
local b = entity({ id = 1001, job = xi.job.WAR, maxMp = 0, hpp = 10, bag = { potion } })
check(turn(b) == nil, 'HP 10%, no healer, carries a Potion: not used without a rule')
b = entity({ id = 1002, mpp = 5, bag = { ether } })
check(turn(b) == nil, 'MP 5%, carries an Ether and no juice: not used without a rule')

-- 2. juices: MP under the mate's mark (squad_juice.MP_BELOW), no Refresh: the one with the most MP
b = entity({ id = 1003, mpp = 50, bag = { orange, potion, melon } })
check(turn(b) == melon, 'MP 50% in a fight: drinks the Melon Juice (more MP than Orange)')
b = entity({ id = 1004, mpp = 50, engaged = false, bag = { orange } })
check(turn(b) == orange, 'out of a fight too, as a mate')
b = entity({ id = 1005, mpp = 50, bag = { orange }, effects = { [xi.effect.REFRESH] = true } })
check(turn(b) == nil, 'Refresh on: no juice')
b = entity({ id = 1006, mpp = 80, bag = { orange } })
check(turn(b) == nil, 'MP 80%: no juice')
b = entity({ id = 1007, mpp = 50, bag = { orange } })
check(turn(b, { resting = true }) == nil, 'resting: no juice (an item would stand it up)')
b = entity({ id = 1008, job = xi.job.WAR, maxMp = 0, mpp = 0, bag = { orange } })
check(turn(b) == nil, 'no MP at all: no juice')
b = entity({ id = 1013, mpp = 50, engaged = false, bag = { orange } })
used = {}
check(P.juice(b, {}) and used[1] == orange, 'before it sits down to rest (bots.lua asks P.juice): drinks')

-- 3. food in a fight, not out of it
b = entity({ id = 1009, job = xi.job.WAR, maxMp = 0, bag = { food } })
check(turn(b) == food, 'in a fight with no food on: eats')
b = entity({ id = 1010, job = xi.job.WAR, maxMp = 0, engaged = false, bag = { food } })
check(turn(b) == nil, 'out of a fight: does not eat')

-- 4. a medicine for a status it has, as a squad mate (squad_meds.lua: no healer near: at once)
b = entity({ id = 1011, bag = { potion, echo }, effects = { [xi.effect.SILENCE] = true } })
check(turn(b) == echo, 'a silenced Black Mage: uses its Echo Drops')
check(said[#said] ~= nil and said[#said].name == 'Bot' and said[#said].text:find('Echo Drops', 1, true) ~= nil,
    'it says so in party chat, as a mate ("*uses Echo Drops*")')
b = entity({ id = 1014, job = xi.job.WAR, maxMp = 0, bag = { echo }, effects = { [xi.effect.SILENCE] = true } })
check(turn(b) == nil, 'a silenced Warrior keeps its Echo Drops (Silence matters only to a caster, as for a mate)')
b = entity({ id = 1015, job = xi.job.WAR, maxMp = 0, engaged = false, bag = { antidote }, effects = { [xi.effect.POISON] = true } })
check(turn(b) == antidote, 'poisoned after the fight: uses its Antidote (not only while engaged)')
b = entity({ id = 1016, bag = { remedy, echo }, effects = { [xi.effect.SILENCE] = true } })
check(turn(b) == echo, 'Echo Drops before a Remedy for Silence (squad_meds.lua meds.order)')

-- (2026-12-09 review) the use is said only once the item is out of its bag (members.whenUsed): an interrupted use says nothing,
-- and the next try (after the item gap) uses it
local lines = #said
interrupted = true
b = entity({ id = 1017, bag = { echo }, effects = { [xi.effect.SILENCE] = true } })
check(turn(b) == echo and #said == lines, 'an interrupted Echo Drops (still in its bag): no "*uses Echo Drops*" line')
interrupted = false
b.vars.GAMBIT_ITEM_AT = 0
check(turn(b) == echo and #said == lines + 1 and #b.bag == 0, 'the next try uses it and says so then')
b = entity({ id = 1018, mpp = 50, bag = { orange, orange } })
interrupted = true
check(turn(b) == orange and #said == lines + 1, 'an interrupted juice: no "*drinks*" line')
interrupted = false

-- 5. one item at a time: a use 5 s ago holds the next one
b = entity({ id = 1012, mpp = 50, bag = { orange } })
b.vars.GAMBIT_ITEM_AT = clock + 10 - 2
check(turn(b) == nil, 'an item used 2 s ago: waits')

io.write(string.format('test_bots_items_like_mates: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
