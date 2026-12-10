-- (2026-12-09, review of the squad / bot unification) the Lua parts of the review fixes that no other test covers:
--  * !idle finds its members without the database (members.here), and stops a bot as well as a squad mate;
--  * a bot's engage delay is dropped when nothing is to be fought (SquadEngageWaitReset), as a squad mate's controller does;
--  * bots.lua calls the squad bindings directly (no fallbacks for an older map server: the Lua and the binary ship together);
--  * a character's pet pick is made again when its level changed (squad.lua squadPetId).
--   luajit test_review_fixes_1209.lua <server root>
local server = assert(arg[1], 'usage: test_review_fixes_1209.lua <server root>')
local luaDir = string.format('%s/modules/custom/lua', server)
local passed, failed = 0, 0
local function check(c, l)
    if c then
        passed = passed + 1
    else
        failed = failed + 1
        io.write('FAIL: ', l, '\n')
    end
end

local function readAll(path)
    local f = assert(io.open(path, 'r'))
    local text = f:read('*a')
    f:close()
    return text
end

print = function()
end

-----------------------------------
-- 1. !idle: members.here, no GetSquad
-----------------------------------
xi = { objType = { PC = 1, TRUST = 4, MOB = 2 }, squad = {}, msg = { channel = { SYSTEM_3 = 29 } } }
local squadReads = 0
GetSquad = function()
    squadReads = squadReads + 1
    return {}
end

BotIsBot = function(id)
    return id >= 21000000
end

local function entity(id, kind)
    local e = { id = id, kind = kind, vars = {}, autoAttack = true, engaged = true }
    function e:getID()
        return self.id
    end

    function e:getObjType()
        return self.kind
    end

    function e:getZoneID()
        return 100
    end

    function e:isAlive()
        return true
    end

    function e:isEngaged()
        return self.engaged
    end

    function e:disengage()
        self.engaged = false
    end

    function e:setAutoAttackEnabled(on)
        self.autoAttack = on
    end

    function e:getLocalVar(k)
        return self.vars[k] or 0
    end

    function e:setLocalVar(k, v)
        self.vars[k] = v
    end

    function e:getMainJob()
        return 1
    end

    return e
end

local mate = entity(1700, xi.objType.TRUST)
mate.vars.SQUAD_ID = 3
local bot = entity(21000005, xi.objType.PC)
local player = entity(10, xi.objType.PC)
player.charVars = {}
function player:getPartyWithTrusts()
    return { player, bot, mate }
end

function player:getCharVar(k)
    return self.charVars[k] or 0
end

function player:setCharVar(k, v)
    self.charVars[k] = v
end

function player:timer()
    return nil
end

function player:printToPlayer()
    return nil
end

local moduleStub = {}
function moduleStub.addOverride()
    return nil
end

package.preload['modules/module_utils'] = function()
    Module = {}
    function Module.new()
        return moduleStub
    end

    return true
end

package.preload['modules/custom/lua/squad_members'] = function()
    return dofile(string.format('%s/squad_members.lua', luaDir))
end

local idleCommand = nil
xi.module = { registerCommand = function(name, command)
    if name == 'idle' then
        idleCommand = command
    end
end }

dofile(string.format('%s/squad_idle.lua', luaDir))
check(idleCommand ~= nil, '!idle is registered')
idleCommand.onTrigger(player, 'on')
check(mate.vars.SQUAD_IDLE == 1 and bot.vars.SQUAD_IDLE == 1, '!idle on: the squad mate and the bot are both stopped')
check(mate.autoAttack == false and not mate.engaged, 'the mate lets go of the fight and its auto attack is off')
check(bot.engaged and bot.autoAttack, 'the bot stops itself (bots.lua reads SQUAD_IDLE): no trust calls on it')
check(player.vars.SQUAD_IDLE == nil, 'never you')
idleCommand.onTrigger(player, 'off')
check(mate.vars.SQUAD_IDLE == 0 and bot.vars.SQUAD_IDLE == 0 and mate.autoAttack, '!idle off: both go on')
check(squadReads == 0, 'no squad read from the database (members.here, not members.present)')

-----------------------------------
-- 2. bots.lua: the bindings, called directly; the engage delay dropped when nothing is to be fought
-----------------------------------
local bots = readAll(string.format('%s/bots.lua', luaDir))
check(bots:find("rawget(_G, 'Squad", 1, true) == nil, 'bots.lua calls the Squad* bindings directly (no fallbacks for an older map server)')
check(bots:find('CAMP_FIGHT = 20', 1, true) == nil, 'no copy of the camp fight radius')
check(bots:find('if target == nil and (camp or not leader:isEngaged()) then\n            SquadEngageWaitReset(bot)', 1, true) ~= nil,
    'nothing to fight: the engage delay is dropped (SquadEngageWaitReset), as for a squad mate')
local cpp = readAll(string.format('%s/modules/custom/cpp/squad.cpp', server))
check(cpp:find('::lua.set_function("SquadEngageWaitReset", squadEngageWaitReset);', 1, true) ~= nil and
    cpp:find('::lua.set_function("SquadBotOrderedTarget", squadBotOrderedTarget);', 1, true) ~= nil, 'xi_map registers the bindings')
for name in bots:gmatch('[^%w_](Squad%u[%w]+)%(') do
    check(cpp:find(string.format('::lua.set_function("%s"', name), 1, true) ~= nil or
        readAll(string.format('%s/modules/custom/cpp/bots.cpp', server)):find(string.format('"%s"', name), 1, true) ~= nil,
        string.format('bots.lua calls %s: a binding of the map server', name))
end

-----------------------------------
-- 3. squad.lua squadPetId: a character's pick goes with its level
-----------------------------------
local squad = readAll(string.format('%s/squad.lua', luaDir))
local petId = squad:match('local function squadPetId%(mob%).-\n    end\n') or ''
check(petId:find("mob:getLocalVar('SQUAD_PET_PICK_LVL') ~= lvl", 1, true) ~= nil and
    petId:find("mob:setLocalVar('SQUAD_PET_PICK_LVL', lvl)", 1, true) ~= nil, 'a character that levelled picks its pet again')

io.write(string.format('test_review_fixes_1209: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
