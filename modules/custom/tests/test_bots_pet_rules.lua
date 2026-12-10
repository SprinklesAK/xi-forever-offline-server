-- (Gambits-only plan, unified gambits) a bot's pet by its Rule Set, as a squad mate's: the engine's pet commands (Call,
-- Fight, Heel, Reward, Repair, Release, Maneuver) reach a bot through the listener its rule build registers.
-- (2026-12-09, behaviour library) that listener is the squad mates' own (squad_pet_rule.lua P.onRequest), run on the bot
-- itself: the squad's Summoner (squad_summoner.lua) calls its avatar with the bot's own MP and pacts, the squad's Puppetmaster
-- steps (squad_puppet.lua) call the bot's own automaton and use real maneuvers. bots_pets.lua's own pet loop stands down while
-- the rules decide (Pets.byRules), and for every Summoner the engine runs. The real bots_pets.lua, squad_pet_rule.lua,
-- squad_summoner.lua, squad_puppet.lua, squad_members.lua, pets_data.lua and gambits_member.lua are loaded with stand-ins for
-- the engine; the Beastmaster and Dragoon call and Reward steps are squad.lua's (xi.squad.petRule), stood in here.
--   luajit test_bots_pet_rules.lua <server root>
local SERVER = assert(arg[1], 'usage: test_bots_pet_rules.lua <server root>')
package.path = SERVER .. '/?.lua;' .. package.path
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

local logs = {}
print = function(s)
    logs[#logs + 1] = tostring(s)
end

dofile(SERVER .. '/scripts/globals/gambits.lua')
xi = rawget(_G, 'xi') or {}
xi.recast = { ABILITY = 1 }
xi.job = { BST = 9, DRG = 14, SMN = 15, PUP = 18, WAR = 1 }
xi.petId = { WYVERN = 48, AUTOMATON = 69, CARBUNCLE = 8, IFRIT = 10, GARUDA = 13, HARE_FAMILIAR = 22, COURIER_CARRIE = 21,
    SHEEP_FAMILIAR = 23, CRAB_FAMILIAR = 24, TIGER_FAMILIAR = 25, AMIGO_SABOTENDER = 70 }
xi.magic = { spell = { CARBUNCLE = 296, IFRIT = 288, GARUDA = 291 } }
xi.effect = { OVERLOAD = 299, FIRE_MANEUVER = 300, ICE_MANEUVER = 301, WIND_MANEUVER = 302, EARTH_MANEUVER = 303,
    THUNDER_MANEUVER = 304, WATER_MANEUVER = 305, LIGHT_MANEUVER = 306, DARK_MANEUVER = 307 }
xi.petType = { AUTOMATON = 3 }
xi.petName = { MK_IV = 1 }
xi.item = { HARLEQUIN_FRAME = 1, HARLEQUIN_HEAD = 2, VALOREDGE_FRAME = 3, VALOREDGE_HEAD = 4, ANIMATOR = 17859 }
xi.slot = { RANGED = 2 }
xi.inv = { INVENTORY = 0 }
xi.automaton = { frame = { HARLEQUIN = 32, VALOREDGE = 33 }, head = { HARLEQUIN = 1, VALOREDGE = 2 } }
local scrolls = false
xi.bots = { scrollsOn = function()
    return scrolls
end }
xi.squad = {}

local MP_COST = { [296] = 5, [288] = 7, [291] = 7 }
GetSpell = function(id)
    return { getMPCost = function()
        return MP_COST[id]
    end }
end

local recastOf = {}
GetAbility = function(id)
    return { getRecastID = function()
        return 210 + (recastOf[id] or 0)
    end }
end

local abilities = {}
BotAbility = function(id, abilityId, target)
    abilities[#abilities + 1] = { id = id, ability = abilityId, target = target }
    return true
end

BotIsBot = function(id)
    return id >= 1000
end

-- the C++ pet helpers, for a squad mate or a character (squad.cpp toPetMember)
SquadHasPet = function(member)
    return member:getPet() ~= nil
end
SquadSpawnPet = function(member, petId)
    member:spawnPet(petId)
    return member:getPet() ~= nil
end
local petAttacks = {}
SquadPetAttack = function(member, target)
    petAttacks[#petAttacks + 1] = target
    member:petAttack(target)
end
GetSystemTime = function()
    return clock
end
GetPlayerByID = function()
    return nil
end
xi.objType = { PC = 1, TRUST = 4 }
xi.jobAbility = { FIRE_MANEUVER = 141, ICE_MANEUVER = 142, WIND_MANEUVER = 143, EARTH_MANEUVER = 144, THUNDER_MANEUVER = 145,
    WATER_MANEUVER = 146, LIGHT_MANEUVER = 147, DARK_MANEUVER = 148 }
xi.msg = { channel = { SYSTEM_3 = 29 } }
xi.animation = { HEALING = 33 }
xi.zoneMisc = { PET = 1 }
xi.mod = {}
package.preload['modules/module_utils'] = function()
    Module = {}
    function Module:new()
        return { addOverride = function()
        end }
    end

    return true
end

local function pet(t)
    local p = { hp = t.hp or 100, maxHp = 1000, target = t.target, petId = t.petId }
    function p:getHPP()
        return math.floor(self.hp * 100 / self.maxHp)
    end
    function p:getMaxHP()
        return self.maxHp
    end
    function p:addHP(n)
        self.hp = math.min(self.maxHp, self.hp + n)
    end
    function p:getTarget()
        return self.target
    end
    function p:getPetID()
        return self.petId
    end
    function p:getName()
        return 'Pet'
    end
    function p:isAlive()
        return self.hp > 0
    end
    function p:setMobAbilityEnabled()
    end
    function p:addListener()
    end

    return p
end

local function mob(id)
    local m = { id = id, alive = true }
    function m:getID()
        return self.id
    end
    function m:isAlive()
        return self.alive
    end

    return m
end

local function bot(t)
    t.vars = t.vars or {}
    t.vars.GAMBIT_LEADER = t.vars.GAMBIT_LEADER or (t.id or 1001) -- (its own leader: a bot hunting alone)
    local b = { id = t.id or 1001, job = t.job, lvl = t.lvl or 50, vars = t.vars or {}, engine = t.engine or false, mp = t.mp or 500,
        maxMp = t.maxMp or 500, pet = t.pet, target = t.target, effects = t.effects or {}, recasts = {}, spawned = {}, attacked = {},
        retreats = 0, despawns = 0, spells = t.spells or {}, overload = t.overload or 0, charVars = { ['[Bot]Puppet'] = t.puppet or 0 },
        attach = {}, bag = {}, ranged = t.ranged or 0, subSkill = t.subSkill or 0 }
    function b:getID()
        return self.id
    end
    function b:getObjType()
        return xi.objType.PC
    end
    function b:getName()
        return 'Bot'
    end
    function b:getPacketName()
        return 'Bot'
    end
    function b:isAlive()
        return true
    end
    function b:getAnimation()
        return 0
    end
    function b:canUseMisc()
        return true
    end
    function b:getCurrentAction()
        return 0
    end
    function b:isInEvent()
        return false
    end
    function b:printToPlayer(text, channel, name)
        self.said = self.said or {}
        self.said[#self.said + 1] = text
    end
    function b:getMod()
        return 0
    end
    function b:isEngaged()
        return self.target ~= nil
    end
    function b:getMainJob()
        return self.job
    end
    function b:getMainLvl()
        return self.lvl
    end
    function b:getSubJob()
        return 0
    end
    function b:getSubLvl()
        return 0
    end
    function b:isDead()
        return false
    end
    function b:getPet()
        return self.pet
    end
    function b:spawnPet(id)
        self.spawned[#self.spawned + 1] = id
        self.pet = pet({ petId = id })
    end
    function b:despawnPet()
        self.despawns = self.despawns + 1
        self.pet = nil
    end
    function b:petAttack(target)
        self.attacked[#self.attacked + 1] = target
        if self.pet then
            self.pet.target = target
        end
    end
    function b:petRetreat()
        self.retreats = self.retreats + 1
        if self.pet then
            self.pet.target = nil
        end
    end
    function b:getTarget()
        return self.target
    end
    function b:getLocalVar(k)
        return self.vars[k] or 0
    end
    function b:setLocalVar(k, v)
        self.vars[k] = v
    end
    function b:getCharVar(k)
        return self.charVars[k] or 0
    end
    function b:setCharVar(k, v)
        self.charVars[k] = v
    end
    function b:getGambitsEnabled()
        return self.engine
    end
    function b:getMP()
        return self.mp
    end
    function b:getMaxMP()
        return self.maxMp
    end
    function b:getMPP()
        return math.floor(self.mp * 100 / self.maxMp)
    end
    function b:delMP(n)
        self.mp = self.mp - n
    end
    function b:hasSpell(id)
        return self.spells[id] == true
    end
    function b:hasStatusEffect(e)
        return (self.effects[e] or 0) > 0
    end
    function b:countEffect(e)
        return self.effects[e] or 0
    end
    function b:hasRecast(_, id)
        return self.recasts[id] == true
    end
    function b:getOverloadChance()
        return self.overload
    end
    function b:getAutomatonName()
        return 'Mk'
    end
    function b:hasAttachment(id)
        return self.attach[id] == true
    end
    function b:unlockAttachment(id)
        self.attach[id] = true
    end
    function b:getAutomatonFrame()
        return 0
    end
    function b:setAutomatonFrame()
    end
    function b:getAutomatonHead()
        return 0
    end
    function b:setAutomatonHead()
    end
    function b:getWeaponSubSkillType()
        return self.subSkill
    end
    function b:hasItem(id)
        return self.bag[id] == true
    end
    function b:addItem(id)
        self.bag[id] = true
        return true
    end
    function b:equipItem(id, _, slot)
        if self.bag[id] and slot == xi.slot.RANGED then
            self.ranged = id
            self.subSkill = 10
        end
    end
    function b:getMainJobLvl()
        return self.lvl
    end
    function b:addListener(event, name, fn)
        self.listeners = self.listeners or {}
        self.listeners[event] = fn
    end
    function b:removeListener()
    end

    return b
end

local Pets = dofile(SERVER .. '/modules/custom/lua/bots_pets.lua')
package.loaded['modules/custom/lua/bots_pets'] = Pets
local members = dofile(SERVER .. '/modules/custom/lua/squad_members.lua')
package.loaded['modules/custom/lua/squad_members'] = members
local S = dofile(SERVER .. '/modules/custom/lua/squad_summoner.lua')
package.loaded['modules/custom/lua/squad_summoner'] = S
xi.squad.summoner = S
dofile(SERVER .. '/modules/custom/lua/squad_puppet.lua')
local PU = SQUAD_PUPPET
local petRule = dofile(SERVER .. '/modules/custom/lua/squad_pet_rule.lua')
package.loaded['modules/custom/lua/squad_pet_rule'] = petRule
local C = petRule.COMMANDS
local RULED = { SQUAD_HAS_SET = 1, SQUAD_PET_BYRULES = 1 }

-- squad.lua's own Beastmaster / Dragoon steps (xi.squad.petRule: the jug of its level or the one named, the wyvern; Reward):
-- recorded here, their own tests are squad.lua's
local steps = {}
xi.squad.petRule = {
    call = function(mob, opts)
        steps[#steps + 1] = { 'call', mob = mob, opts = opts }
        mob:spawnPet(mob:getMainJob() == xi.job.DRG and xi.petId.WYVERN or xi.petId.HARE_FAMILIAR)
        return true
    end,
    tend = function(mob, anyHp, byRule)
        steps[#steps + 1] = { 'tend', mob = mob, anyHp = anyHp, byRule = byRule }
        return true
    end,
}

local function copy(t)
    local out = {}
    for k, v in pairs(t) do
        out[k] = v
    end

    return out
end

local function run(b, command)
    return petRule.run(b, command)
end

-- 1. who decides the pet
check(not Pets.byRules(bot({ job = xi.job.BST, vars = copy(RULED) })), 'engine off: bots_pets.lua decides')
check(Pets.byRules(bot({ job = xi.job.BST, engine = true, vars = copy(RULED) })), 'BST with a set on the engine: the rules decide')
check(Pets.byRules(bot({ job = xi.job.PUP, engine = true, vars = copy(RULED) })), 'PUP with a set: the rules decide')
check(not Pets.byRules(bot({ job = xi.job.BST, engine = true, vars = { SQUAD_PET_BYRULES = 1 } })), 'no set: bots_pets.lua decides')
check(Pets.byRules(bot({ job = xi.job.SMN, engine = true, vars = copy(RULED) })),
    'SMN on the engine: the squad\'s Summoner decides (squad_summoner.lua, also with no pet command)')
check(Pets.byRules(bot({ job = xi.job.SMN, engine = true })), 'SMN on the engine with no set: the squad\'s Summoner too')
check(not Pets.byRules(bot({ job = xi.job.SMN })), 'SMN off the engine: bots_pets.lua, as before')

-- 2. the old loop stands down under the rules, and runs as before without them
local enemy = mob(5001)
local b = bot({ job = xi.job.BST, engine = true, vars = copy(RULED), lvl = 30 })
Pets.fight(b, {}, enemy)
check(#b.spawned == 0 and #b.attacked == 0, 'ruled: no pet called or sent by bots_pets.lua')
b = bot({ job = xi.job.BST, lvl = 30 })
Pets.fight(b, {}, enemy)
check(#b.spawned == 1 and #b.attacked == 1, 'not ruled: the pet is called and sent as before')
b = bot({ job = xi.job.BST, lvl = 30, pet = pet({ hp = 300 }) })
Pets.fight(b, {}, enemy)
check(b.pet.hp > 300, 'not ruled: a hurt pet is tended as before')
b = bot({ job = xi.job.BST, engine = true, vars = copy(RULED), lvl = 30, pet = pet({ hp = 300 }) })
Pets.fight(b, {}, enemy)
check(b.pet.hp == 300, 'ruled: no tending without a Reward rule')
b = bot({ job = xi.job.SMN, engine = true, lvl = 30, target = enemy })
Pets.fight(b, {}, enemy)
check(#b.spawned == 0, 'a Summoner on the engine: bots_pets.lua calls no avatar of its own')

-- 3. Call: the squad's steps, carried out on the bot
local hare = 0
for i, name in ipairs(petRule.JUGS) do
    if name == 'HARE_FAMILIAR' then
        hare = i
    end
end
steps = {}
b = bot({ job = xi.job.BST, lvl = 30, engine = true, vars = copy(RULED) })
check(run(b, C.CALL) == true and b.spawned[1] ~= nil, 'BST Call: a jug pet (squad.lua petRule.call)')
check(steps[1].mob == b and steps[1].opts.byRule == true and steps[1].opts.jug == nil, 'BST Call: on the bot itself, by the rule')
steps = {}
b = bot({ job = xi.job.BST, lvl = 30 })
run(b, C.CALL + petRule.WHICH_STEP * hare)
check(steps[1].opts.jug == 'HARE_FAMILIAR', 'BST Call: the named jug pet is passed on')
b = bot({ job = xi.job.BST, lvl = 30, pet = pet({}) })
steps = {}
check(run(b, C.CALL) == false and #steps == 0, 'Call with a pet out: nothing')
b = bot({ job = xi.job.DRG, lvl = 30 })
check(run(b, C.CALL) == true and b.spawned[1] == xi.petId.WYVERN, 'DRG Call: its wyvern')
b = bot({ job = xi.job.PUP, lvl = 30 })
check(run(b, C.CALL) == true and b.spawned[1] == PU.CHARACTER_PET_ID, 'PUP Call: its own automaton (the frame it has set)')
check(b:getLocalVar('SQUAD_PUP_HAD') == 1, 'PUP Call: noted as out, as for a mate')
b = bot({ job = xi.job.PUP, lvl = 30 })
b.vars.SQUAD_CS_HIDDEN = 1
check(run(b, C.CALL) == false and #b.spawned == 0, 'PUP Call: not while hidden in a cutscene (the squad\'s calm test)')

-- 3b. a Puppetmaster gets the job quest's Animator once and wears it (the game refuses maneuvers without one)
b = bot({ job = xi.job.PUP, lvl = 30 })
run(b, C.CALL)
check(b.ranged == xi.item.ANIMATOR and b:getCharVar('[Bot]Animator') == 1, 'PUP Call: the Animator is given and worn')
b = bot({ job = xi.job.PUP, lvl = 30 })
b.charVars['[Bot]Animator'] = 1
run(b, C.CALL)
check(b.ranged == 0 and not b.bag[xi.item.ANIMATOR], 'PUP Call: a bot that had its Animator once gets no second one')
b = bot({ job = xi.job.PUP, lvl = 30 })
b.charVars['[Bot]Animator'] = 1
b.bag[xi.item.ANIMATOR] = true
run(b, C.CALL)
check(b.ranged == xi.item.ANIMATOR, 'PUP Call: its own Animator from the bag is put back on')

-- 4. a Summoner: the squad's Summoner (squad_summoner.lua S.ruleCall), with the bot's own MP and pacts
b = bot({ job = xi.job.SMN, lvl = 30, mp = 400, target = enemy })
check(run(b, C.CALL + petRule.WHICH_STEP * 105) == true and b.spawned[1] == xi.petId.GARUDA, 'SMN Call: the named avatar')
check(b.mp == 393, 'SMN Call: the summon MP is paid')
b = bot({ job = xi.job.SMN, lvl = 5, target = enemy })
check(run(b, C.CALL + petRule.WHICH_STEP * 105) == false and #b.spawned == 0, 'SMN Call: a named avatar above its level: none')
scrolls = true
b = bot({ job = xi.job.SMN, lvl = 30, target = enemy })
check(run(b, C.CALL + petRule.WHICH_STEP * 105) == false, 'SMN Call: spells from scrolls, no pact with Garuda: none')
b = bot({ job = xi.job.SMN, lvl = 30, target = enemy, spells = { [291] = true } })
check(run(b, C.CALL + petRule.WHICH_STEP * 105) == true, 'SMN Call: spells from scrolls, the pact won: Garuda')
scrolls = false
b = bot({ job = xi.job.SMN, lvl = 30, mp = 100, maxMp = 500 })
check(run(b, C.CALL) == true and #b.spawned == 1, 'SMN Call by a rule at 20% MP: called, as a squad Summoner')
b = bot({ job = xi.job.SMN, lvl = 30, mp = 3, maxMp = 500 })
check(run(b, C.CALL) == false and #b.spawned == 0, 'SMN Call: less MP than the summon costs: none')
b = bot({ job = xi.job.SMN, lvl = 30, mp = 400, pet = pet({ petId = xi.petId.IFRIT }) })
check(run(b, C.RELEASE) == true and b.despawns == 1, 'SMN Release: the avatar goes')

-- 5. Fight, Heel, Release
b = bot({ job = xi.job.DRG, pet = pet({}), target = enemy })
check(run(b, C.FIGHT) == true and b.attacked[1] == enemy, 'Fight: the pet is sent at its enemy')
check(run(b, C.FIGHT) == false, 'Fight: already on it')
b = bot({ job = xi.job.DRG, pet = pet({}) })
check(run(b, C.FIGHT) == false, 'Fight: no enemy')
b = bot({ job = xi.job.DRG, pet = pet({ target = enemy }) })
check(run(b, C.HEEL) == true and b.retreats == 1, 'Heel: the pet comes back')
check(run(b, C.HEEL) == false, 'Heel: an idle pet: nothing')
b = bot({ job = xi.job.DRG, pet = pet({}) })
check(run(b, C.RELEASE) == true and b.despawns == 1, 'Release: the pet is sent away')
check(run(b, C.RELEASE) == false, 'Release: no pet')

-- 6. Reward, Repair
steps = {}
b = bot({ job = xi.job.BST, pet = pet({ hp = 400 }) })
check(run(b, C.REWARD) == true and steps[1][1] == 'tend' and steps[1].byRule == true, 'Reward: the squad\'s tending, by the rule')
steps = {}
b = bot({ job = xi.job.DRG, pet = pet({ hp = 400 }) })
check(run(b, C.REWARD) == false and #steps == 0, 'Reward: not a Beastmaster')
b = bot({ job = xi.job.PUP, lvl = 20, pet = pet({ hp = 400 }) })
check(run(b, C.REPAIR) == true and b.pet.hp == 750, 'Repair: the squad Puppetmaster\'s share')
b = bot({ job = xi.job.PUP, lvl = 10, pet = pet({ hp = 400 }) })
check(run(b, C.REPAIR) == false, 'Repair: below level 15')

-- 7. Maneuver: the real ability, the next missing one of the preset of its frame
abilities = {}
b = bot({ job = xi.job.PUP, lvl = 30, pet = pet({}) })
b.getAutomatonFrame = function()
    return 33 -- (Valoredge: the melee preset, fire / thunder / wind)
end
b.effects[xi.effect.FIRE_MANEUVER] = 1
check(run(b, C.MANEUVER) == true and abilities[1].ability == 145 and abilities[1].target == b,
    'Maneuver: Valoredge melee preset, fire up: thunder next, the real ability')
abilities = {}
clock = clock + 20
check(run(b, C.MANEUVER + petRule.WHICH_STEP * 7) == true and abilities[1].ability == 147, 'Maneuver: the named element')
abilities = {}
clock = clock + 20
b.overload = 60
check(run(b, C.MANEUVER) == false and #abilities == 0, 'Maneuver: overload chance too high')
b.overload = 0
clock = clock + 20
b.effects[xi.effect.OVERLOAD] = 1
check(run(b, C.MANEUVER) == false, 'Maneuver: Overloaded')
b.effects[xi.effect.OVERLOAD] = 0
check(run(b, C.MANEUVER) == true, 'Maneuver: again when free')
abilities = {}
check(run(b, C.MANEUVER) == false and #abilities == 0, 'Maneuver: the maneuvers\' shared wait (PU.MANEUVER_SECS)')

-- 8. the engine's request reaches it through the listener the build registers: the mates' own, answered in SQUAD_PET_DONE
local GM = dofile(SERVER .. '/modules/custom/lua/gambits_member.lua')
check(GM.BOT_LISTENERS == nil, 'gambits_member.lua: no bot-only listener handlers any more')
b = bot({ job = xi.job.DRG, lvl = 30 })
petRule.onRequest(b, C.CALL)
check(b:getLocalVar('SQUAD_PET_DONE') == 1 and b.spawned[1] == xi.petId.WYVERN, 'request: done = 1 when the pet came out')
petRule.onRequest(b, C.CALL)
check(b:getLocalVar('SQUAD_PET_DONE') == 0, 'request: done = 0 when nothing was done')
b = bot({ job = xi.job.WAR, lvl = 30 })
petRule.onRequest(b, C.FIGHT)
check(b:getLocalVar('SQUAD_PET_DONE') == 0, 'request: a job with no pet: done = 0')

-- 9. the rule build's listeners are put on a bot as they are (not on the player), anything else is reported
local leader = bot({ id = 1, job = xi.job.WAR })
b = bot({ id = 1002, job = xi.job.DRG })
local proxy = GM.proxy(b, leader)
logs = {}
local buildHandler = function()
end
for _, event in ipairs({ 'SQUAD_PET_REQUEST', 'SQUAD_PACT_REQUEST', 'SQUAD_ITEM_REQUEST' }) do
    proxy:addListener(event, event, buildHandler)
    check(b.listeners ~= nil and b.listeners[event] == buildHandler, string.format('the build\'s %s listener is put on the bot', event))
end

local unsupported = false
for _, line in ipairs(logs) do
    if line:find('REQUEST', 1, true) then
        unsupported = true
    end
end
check(not unsupported, 'no "unsupported listener" line for the three requests')
proxy:addListener('SOMETHING_NEW', 'X', buildHandler)
check(b.listeners.SOMETHING_NEW == nil and logs[#logs] ~= nil and logs[#logs]:find('SOMETHING_NEW', 1, true) ~= nil,
    'another listener is reported, not put on the bot')
local me = bot({ id = 7, job = xi.job.SMN })
proxy = GM.proxy(me, me)
proxy:addListener('SQUAD_PACT_REQUEST', 'SQUAD_PACT_REQUEST', buildHandler)
check(me.listeners == nil, 'the player (!gambits): no listener (Use item, pact and pet rules are left out for you)')

-- 10. the member layer: a bot's facts
b = bot({ id = 1003, job = xi.job.SMN, vars = { GAMBIT_LEADER = 1003 } })
check(members.isCharacter(b) and members.idOf(b) == 1003 and members.ownerOf(b) == b, 'a bot alone: its own id, its own leader')
b.vars.GAMBIT_LEADER = 0
check(members.ownerOf(b) == nil, 'a bot no engine runs: no owner')

-- 11. the source: no read of the removed squad_ws.lua, no bot in squad.lua's skillchain roles, no bot-only pet command
local function read(path)
    local f = assert(io.open(SERVER .. path, 'rb'))
    local text = f:read('*a')
    f:close()
    return text
end
-- (2026-12-10, #77) the old squad_ws module (skillchain roles, WS settings) only; squad_ws_pref (the preferred list) is allowed
check(not read('/modules/custom/lua/gambits_member.lua'):find("'modules/custom/lua/squad_ws'", 1, true), 'gambits_member.lua: no squad_ws.lua')
check(not read('/modules/custom/lua/bots_party.lua'):find('xi.squad.skillchainRoles', 1, true), 'bots_party.lua: no skillchain roles call')
check(not read('/modules/custom/lua/squad.lua'):find('local function skillchainRoles', 1, true), 'squad.lua: no skillchain roles')
check(not read('/modules/custom/lua/bots_pets.lua'):find('function Pets.command', 1, true), 'bots_pets.lua: no Pets.command copy')

print = io.write
io.write(string.format('test_bots_pet_rules: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
