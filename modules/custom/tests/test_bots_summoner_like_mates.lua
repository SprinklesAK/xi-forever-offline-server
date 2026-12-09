-- (2026-12-09, behaviour library) a Summoner bot of your party runs the squad's own Summoner (squad_summoner.lua), as a squad
-- mate does: a Blood Pact rule borrows another avatar only by paying its summon (no free swap), the avatar of its Summoner
-- settings comes back after a borrowed pact, "Burst pact" picks the pact of the skillchain's element, a pact with no avatar
-- out calls the avatar for it, a party buff reserved by another Summoner is left to it, the avatar is released when the bot
-- sits down to rest, and the pact goes off as the real job ability. The real squad_summoner.lua and squad_members.lua are
-- loaded with stand-ins for the engine.
--   luajit test_bots_summoner_like_mates.lua <server root>
local SERVER = assert(arg[1], 'usage: test_bots_summoner_like_mates.lua <server root>')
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

GetSystemTime = function()
    return clock
end

print = function()
end

xi = {}
xi.objType = { PC = 1, TRUST = 4 }
xi.job = { SMN = 15 }
xi.mod = {}
xi.animation = { HEALING = 33 }
xi.zoneMisc = { PET = 1 }
xi.effect = { ASTRAL_FLOW = 55, HASTE = 33 }
xi.element = { FIRE = 1, ICE = 2, WIND = 3, EARTH = 4, THUNDER = 5, WATER = 6 }
xi.petId = { CARBUNCLE = 8, IFRIT = 10, TITAN = 11, LEVIATHAN = 12, GARUDA = 13, SHIVA = 14, RAMUH = 15, FENRIR = 9 }
xi.magic = { spell = { CARBUNCLE = 296, IFRIT = 288, TITAN = 289, LEVIATHAN = 290, GARUDA = 291, SHIVA = 292, RAMUH = 293, FENRIR = 297 } }
xi.jobAbility = { CLAW = 568, HASTEGA = 571, PUNCH = 560, FIRE_II = 700, FIRE_IV = 701, ROCK_THROW = 580 }
xi.squad = { MEMBER_ID_ME = 2000000000, avatarHas = function()
    return nil
end }

local scrolls = false
xi.bots = { scrollsOn = function()
    return scrolls
end }

-- the player's own checks (job_utils/summoner.lua): base cost 10, nothing in the way
xi.job_utils = { summoner = {
    canUseBloodPact = function()
        return 0
    end,
    getBaseMPCost = function()
        return 10
    end,
} }

-- a skillchain window of this element on the enemy (Burst pact)
local window = nil
xi.combat = { magicBurst = { getMagicBurstTier = function(_, element)
    return (window ~= nil and element == xi.element[window]) and 2 or 0
end } }

GetSpell = function()
    return { getMPCost = function()
        return 7
    end }
end

GetAbility = function(id)
    return { getRecast = function()
        return 60
    end, getRecastID = function()
        return id
    end }
end

BotIsBot = function(id)
    return id >= 2000 and id < 3000
end

local pacts = {}
BotAbility = function(id, abilityId, target)
    pacts[#pacts + 1] = { id = id, ability = abilityId, target = target }
    return true
end

local function pet(petId)
    local p = { petId = petId }
    function p:getPetID()
        return self.petId
    end
    function p:getID()
        return 90000 + self.petId
    end
    function p:isAlive()
        return true
    end
    function p:getCurrentAction()
        return 0
    end
    function p:checkDistance()
        return 2
    end
    function p:getHitboxSize()
        return 1
    end
    function p:setMobAbilityEnabled()
    end
    function p:addListener()
    end
    function p:getName()
        return 'Avatar'
    end

    return p
end

local function character(t)
    local c = { id = t.id, lvl = t.lvl or 50, mp = t.mp or 400, maxMp = 500, vars = t.vars or {}, charVars = t.charVars or {},
        pet = t.pet, target = t.target, anim = 0, spawned = {}, despawns = 0, spells = t.spells or {}, party = {} }
    function c:getID()
        return self.id
    end
    function c:getObjType()
        return xi.objType.PC
    end
    function c:getMainJob()
        return xi.job.SMN
    end
    function c:getMainLvl()
        return self.lvl
    end
    function c:getPacketName()
        return 'Bot'
    end
    function c:getName()
        return 'Bot'
    end
    function c:isAlive()
        return true
    end
    function c:isMob()
        return false
    end
    function c:getMP()
        return self.mp
    end
    function c:getMaxMP()
        return self.maxMp
    end
    function c:delMP(n)
        self.mp = self.mp - n
    end
    function c:getHPP()
        return 100
    end
    function c:getMod()
        return 0
    end
    function c:getAnimation()
        return self.anim
    end
    function c:canUseMisc()
        return true
    end
    function c:hasSpell(id)
        return self.spells[id] == true
    end
    function c:hasStatusEffect()
        return false
    end
    function c:isEngaged()
        return self.target ~= nil
    end
    function c:getTarget()
        return self.target
    end
    function c:checkDistance()
        return 3
    end
    function c:getPet()
        return self.pet
    end
    function c:spawnPet(id)
        self.spawned[#self.spawned + 1] = id
        self.pet = pet(id)
    end
    function c:despawnPet()
        self.despawns = self.despawns + 1
        self.pet = nil
    end
    function c:petAttack()
    end
    function c:getLocalVar(k)
        return self.vars[k] or 0
    end
    function c:setLocalVar(k, v)
        self.vars[k] = v
    end
    function c:getCharVar(k)
        return self.charVars[k] or 0
    end
    function c:setCharVar(k, v)
        self.charVars[k] = v
    end
    function c:getPartyWithTrusts()
        return self.party
    end
    function c:printToPlayer()
    end
    function c:playsBySquadRules()
        return true
    end

    return c
end

SquadHasPet = function(member)
    return member:getPet() ~= nil
end
SquadSpawnPet = function(member, petId)
    member:spawnPet(petId)
    return true
end
SquadPetAttack = function()
end

local leader = character({ id = 1 })
GetPlayerByID = function(id)
    return id == 1 and leader or nil
end

local members = dofile(SERVER .. '/modules/custom/lua/squad_members.lua')
package.loaded['modules/custom/lua/squad_members'] = members
local S = dofile(SERVER .. '/modules/custom/lua/squad_summoner.lua')

local enemy = { id = 5001 }
function enemy:getID()
    return self.id
end
function enemy:isAlive()
    return true
end
function enemy:isMob()
    return true
end
function enemy:getHitboxSize()
    return 1
end
function enemy:hasStatusEffect()
    return false
end
function enemy:getName()
    return 'Mob'
end

local function avatarIndex(name)
    for i, n in ipairs(S.AVATARS) do
        if n == name then
            return i
        end
    end
end

local function bot(t)
    t.id = t.id or 2001
    t.vars = t.vars or {}
    t.vars.GAMBIT_LEADER = 1
    t.vars.SQUAD_PACT_RULES = t.vars.SQUAD_PACT_RULES or 1
    t.vars.SQUAD_HAS_SET = 1
    S.state[t.id] = nil
    return character(t)
end

local function tick(b)
    S.combatTick(b, leader, b.target, clock, S.avatarHas(b, leader), nil)
end

-- 1. the member layer: the bot's settings live under its id, on its party leader
local b = bot({ target = enemy })
check(members.idOf(b) == 2001 and members.ownerOf(b) == leader, 'a bot: its own id, its leader\'s settings')

-- 2. a pact of another avatar: the summon is paid (no free swap), the pact is the real job ability, the chosen avatar comes back
leader.charVars[S.choiceVar(2001)] = avatarIndex('IFRIT')
b = bot({ target = enemy, pet = pet(xi.petId.IFRIT), mp = 400 })
check(S.requestFromEngine(b, leader, xi.jobAbility.HASTEGA, 1) == true, 'Hastega rule: taken on as the bot\'s intent')
tick(b)
check(b.pet ~= nil and b.pet:getPetID() == xi.petId.GARUDA, 'Garuda is called for Hastega')
check(b.mp == 393, 'the summon of the borrowed avatar is paid (7 MP), as for a mate')
check(#pacts == 1 and pacts[1].id == 2001 and pacts[1].ability == xi.jobAbility.HASTEGA and pacts[1].target == leader,
    'Hastega goes off as the bot\'s real job ability, on you')
S.onPactDone(b, xi.jobAbility.HASTEGA, clock)
clock = clock + 5
tick(b)
check(b.pet ~= nil and b.pet:getPetID() == xi.petId.IFRIT, 'after the pact the avatar of its Summoner settings (Ifrit) comes back')
check(b.mp == 386, 'and that summon is paid too')

-- 3. "Burst pact" (ability 0): the pact of the skillchain's element
pacts = {}
leader.charVars[S.choiceVar(2001)] = 0
window = 'FIRE'
b = bot({ target = enemy, pet = pet(xi.petId.IFRIT), lvl = 50 })
check(S.requestFromEngine(b, enemy, 0, 1) == true, 'Burst pact: taken on')
check(S.state[2001].intent ~= nil and S.state[2001].intent.name == 'FIRE_II', 'Burst pact: Fire II for a fire window')
window = nil
b = bot({ target = enemy, pet = pet(xi.petId.IFRIT), lvl = 50 })
check(S.requestFromEngine(b, enemy, 0, 1) == false, 'Burst pact: no window, no pact')

-- 4. a pact with no avatar out (no Call rule in the set): the avatar is called for it
pacts = {}
clock = clock + 100
b = bot({ target = enemy, mp = 300 })
check(S.requestFromEngine(b, enemy, xi.jobAbility.CLAW, 1) == true, 'Claw with no avatar out: taken on')
tick(b)
check(b.pet ~= nil and b.pet:getPetID() == xi.petId.GARUDA and b.mp == 293, 'Garuda is called (and paid) for Claw')
check(#pacts == 1 and pacts[1].ability == xi.jobAbility.CLAW and pacts[1].target == enemy, 'Claw goes off on the enemy')

-- 5. a party buff another Summoner is on its way to (reserved on you) is left to it
leader.vars['SMN_RSV_' .. xi.effect.HASTE] = 5
leader.vars['SMN_RSVT_' .. xi.effect.HASTE] = clock + 30
b = bot({ target = enemy, pet = pet(xi.petId.GARUDA) })
check(S.requestFromEngine(b, leader, xi.jobAbility.HASTEGA, 1) == false, 'Hastega reserved by a squad mate: the bot leaves it')
leader.vars['SMN_RSV_' .. xi.effect.HASTE] = 0

-- 6. resting: the avatar is released when it sits down, and none is called while it rests
b = bot({ pet = pet(xi.petId.GARUDA) })
b.anim = xi.animation.HEALING
S.idleTick(b, leader, clock, nil, nil)
check(b.pet == nil and b.despawns == 1, 'sitting down: the avatar is released')
clock = clock + 1
b = bot({ target = enemy, pet = pet(xi.petId.GARUDA) })
b.anim = xi.animation.HEALING
tick(b)
check(b.pet == nil, 'resting in a fight: released too')
check(S.requestFromEngine(b, enemy, xi.jobAbility.CLAW, 1) == false, 'no pact while it rests')

-- 7. a pact on its way keeps it from sitting down (bots.lua asks bots_party.lua P.pactPending)
b = bot({ target = enemy, pet = pet(xi.petId.GARUDA), mp = 300 })
S.requestFromEngine(b, enemy, xi.jobAbility.CLAW, 1)
check(S.pactPending(b) == true, 'a pact it can pay for is pending')

-- 8. the avatars it has a pact with: its own (spells from scrolls on), not yours
scrolls = true
b = bot({ spells = { [xi.magic.spell.GARUDA] = true } })
local has = S.avatarHas(b, leader)
check(has ~= nil and has('GARUDA') and not has('IFRIT'), 'spells from scrolls: the avatars the bot won itself')
scrolls = false
check(S.avatarHas(b, leader) == nil, 'switch off: every avatar its level allows')

io.write(string.format('test_bots_summoner_like_mates: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
