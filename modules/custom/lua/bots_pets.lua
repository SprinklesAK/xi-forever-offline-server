-----------------------------------
-- FFXI Offline: bot players - pets. Used by bots.lua and bots_hunt.lua (not listed in init.txt).
--
-- A bot on a pet job has its pet out when it fights, in the field (never in town):
--   Dragoon       its wyvern
--   Beastmaster   a jug pet for its level (pets_data.lua); the pet is tended when it is hurt (as Reward does)
--   Summoner      an avatar for its level; it uses a Blood Pact: Rage when it can (the real ability: MP and
--                 the Blood Pact timer apply), and the avatar is released while the bot rests (it costs MP)
--   Puppetmaster  its automaton (the Harlequin head and frame, as the job quest gives)
-- A bot loses its pet when it changes area (it has no game window to carry it over): it calls it again at camp.
-----------------------------------
local Pets = {}

local BST, DRG, SMN, PUP = 9, 14, 15, 18
local RETRY      = 45    -- seconds between two tries to call a pet
local BP_EVERY   = 20    -- seconds between two Blood Pact tries (the server's own timer decides)
local TEND_EVERY = 90    -- seconds between two times a Beastmaster tends its pet
local SUMMON_MPP = 50    -- a Summoner needs this much MP (%) to call its avatar

local okData, data = pcall(require, 'modules/custom/lua/pets_data')
if not okData or type(data) ~= 'table' then
    print('[bots] pets are off: pets_data.lua could not be loaded: ' .. tostring(data))
    data = nil
end

local function now()
    return os.time()
end

local function petOf(bot)
    local ok, pet = pcall(function()
        return bot:getPet()
    end)
    return ok and pet or nil
end

function Pets.hasPetJob(bot)
    local job = bot:getMainJob()
    return job == BST or job == DRG or job == SMN or job == PUP
end

-- A Puppetmaster's automaton: a random frame and head, chosen once per bot and kept ([Bot]Puppet), the way a
-- player settles on a build. Bots unlock the job without doing the quest, so the parts are unlocked here.
local FRAMES = { 'HARLEQUIN', 'VALOREDGE', 'SHARPSHOT', 'STORMWAKER' }
local HEADS  = { 'HARLEQUIN', 'VALOREDGE', 'SHARPSHOT', 'STORMWAKER', 'SOULSOOTHER', 'SPIRITREAVER' }

-- its attachments, by frame (item ids from sql/item_puppet.sql; names in item_basic aren't unique, so ids):
-- what a player of that build would fit first. The game refuses ones the head and frame have no element room for.
local ATTACH = {
    VALOREDGE  = { 8449, 8545, 8451, 8450, 8453, 8546, 8577, 8454, 8641, 8609, 8610, 8643 },            -- tank
    HARLEQUIN  = { 8449, 8450, 8451, 8453, 8513, 8514, 8577, 8641, 8673, 8545, 8546, 8456 },            -- all-round
    SHARPSHOT  = { 8514, 8450, 8451, 8453, 8513, 8577, 8641, 8517, 8673, 8456, 8528, 8519 },            -- ranged
    STORMWAKER = { 8482, 8481, 8485, 8673, 8641, 8609, 8675, 8483, 8497, 8643, 8610, 8486 },            -- magic
}
local attachedKey = {}

-- how many it wants fitted by now: a couple at the start, all twelve by the 70s
local function attachCount(level)
    return math.min(12, 2 + math.floor(level / 7))
end

local function pupLevel(bot)
    return bot:getMainJob() == xi.job.PUP and bot:getMainLvl() or bot:getSubLvl()
end

local function frameOf(bot)
    local build = bot:getCharVar('[Bot]Puppet')
    return FRAMES[math.floor(build / 10)] or 'HARLEQUIN'
end

-- the attachments of its list that it owns, in its order
local function owned(bot, frame)
    local out = {}
    for _, id in ipairs(ATTACH[frame] or ATTACH.HARLEQUIN) do
        if bot:hasAttachment(id) then
            out[#out + 1] = id
        end
    end

    return out
end

-- the launcher's "spells from scrolls" switch also covers attachments: on = a Puppetmaster buys them (buyAttachments,
-- in town); off = it gets the ones for its level by itself, more as it levels
local function mustBuy()
    return xi.bots and xi.bots.scrollsOn and xi.bots.scrollsOn() or false
end

-- fits what it owns (BotSetAttachments, bots.cpp), up to its count for its level; again only when that changes
local function fitAttachments(bot, frame)
    if not BotSetAttachments then
        return
    end

    if not mustBuy() then
        local list, n = ATTACH[frame] or ATTACH.HARLEQUIN, attachCount(pupLevel(bot))
        for i = 1, math.min(n, #list) do
            if not bot:hasAttachment(list[i]) then
                bot:unlockAttachment(list[i])
            end
        end
    end

    local have = owned(bot, frame)
    local key = frame .. ':' .. attachCount(pupLevel(bot)) .. ':' .. #have
    if attachedKey[bot:getID()] == key then
        return
    end

    attachedKey[bot:getID()] = key
    BotSetAttachments(bot:getID(), have, attachCount(pupLevel(bot)))
end

-- (spells from scrolls on) in town now and then: a Summoner goes and fights for an avatar pact it doesn't have yet,
-- the way a player does the avatar fights (about 1 in 4 visits once it is ready; the elementals from 20, Fenrir from
-- 60). Off, it has every avatar for its level. Returns the avatar's name when it won one.
function Pets.avatarFights(bot)
    if not (xi.bots and xi.bots.scrollsOn and xi.bots.scrollsOn()) or bot:getMainJob() ~= SMN or not data or not data.PACT_FIGHTS then
        return nil
    end

    if math.random() > 0.25 or not (xi.magic and type(xi.magic.spell) == 'table') then
        return nil
    end

    for _, fight in ipairs(data.PACT_FIGHTS) do
        local sid = xi.magic.spell[fight[1]]
        if sid and bot:getMainLvl() >= fight[2] and not bot:hasSpell(sid) then
            bot:addSpell(sid, { silentLog = true })
            return fight[1]:sub(1, 1) .. fight[1]:sub(2):lower()
        end
    end

    return nil
end

-- (switch on) in town now and then (with its gear shopping, bots.lua): a Puppetmaster buys the next attachments on its list it
-- doesn't own yet, up to its count for its level, when it can spare the gil (about the shop price; keeps half its
-- gil). They are fitted the next time it calls its automaton. Returns how many it bought.
function Pets.buyAttachments(bot)
    if not mustBuy() or (bot:getMainJob() ~= xi.job.PUP and bot:getSubJob() ~= xi.job.PUP) then
        return 0
    end

    local frame = frameOf(bot)
    local want = attachCount(pupLevel(bot)) - #owned(bot, frame)
    local bought = 0
    for _, id in ipairs(ATTACH[frame] or ATTACH.HARLEQUIN) do
        if bought >= math.min(want, 2) then
            break
        end

        if not bot:hasAttachment(id) then
            local okP, price = pcall(function()
                return GetItemByID(id):getBasePrice()
            end)
            price = (okP and tonumber(price) and price > 0) and price or 1500
            if bot:getGil() < price * 2 then
                break -- (saves up for this one before the next)
            end

            bot:delGil(price)
            bot:unlockAttachment(id)
            bought = bought + 1
        end
    end

    return bought
end

local function automatonReady(bot)
    return pcall(function()
        if bot:getAutomatonName() == '' then
            bot:setPetName(xi.petType.AUTOMATON, xi.petName.MK_IV)
        end

        -- (unified gambits) an animator in the ranged slot: the game refuses a maneuver without one (automaton.lua
        -- onManeuverCheck). The job quest gives a player its Animator; a bot unlocks the job without the quest, so it is given
        -- one, once ([Bot]Animator: a bot that sells it gets no second one), and wears it whenever the slot has no animator
        -- (sub skill 10 / 11; the fishing rod comes off for it)
        local subSkill = bot:getWeaponSubSkillType(xi.slot.RANGED)
        if subSkill ~= 10 and subSkill ~= 11 then
            if
                not bot:hasItem(xi.item.ANIMATOR, xi.inv.INVENTORY) and
                bot:getCharVar('[Bot]Animator') == 0
            then
                bot:setCharVar('[Bot]Animator', 1)
                bot:addItem(xi.item.ANIMATOR)
            end

            if bot:hasItem(xi.item.ANIMATOR, xi.inv.INVENTORY) then
                bot:equipItem(xi.item.ANIMATOR, xi.inv.INVENTORY, xi.slot.RANGED)
            end
        end

        local build = bot:getCharVar('[Bot]Puppet')
        if build == 0 then
            build = math.random(1, #FRAMES) * 10 + math.random(1, #HEADS)
            bot:setCharVar('[Bot]Puppet', build)
        end

        local frame = FRAMES[math.floor(build / 10)] or 'HARLEQUIN'
        local head = HEADS[build % 10] or 'HARLEQUIN'
        for _, item in ipairs({ frame .. '_FRAME', head .. '_HEAD' }) do
            if xi.item[item] and not bot:hasAttachment(xi.item[item]) then
                bot:unlockAttachment(xi.item[item])
            end
        end

        if bot:getAutomatonFrame() ~= xi.automaton.frame[frame] then
            bot:setAutomatonFrame(xi.automaton.frame[frame])
        end

        if bot:getAutomatonHead() ~= xi.automaton.head[head] then
            bot:setAutomatonHead(xi.automaton.head[head])
        end

        fitAttachments(bot, frame)
    end)
end

-- (2026-12-09, behaviour library) a bot's own automaton build, readied before the squad's pet command Call spawns it
-- (squad_puppet.lua PU.ruleCall): its frame and head, its attachments, its Animator. true when ready.
xi.bots = xi.bots or {}
xi.bots.automatonReady = automatonReady

-- (Gambits-only plan, unified gambits) which avatar a Summoner bot the engine does not run calls: the one the enemy is
-- weakest to, else one for its level (squad_summoner.lua S.bestFor). Returns the pet id and the avatar's name, or nil.
local function avatarFor(bot, target)
    -- (spells from scrolls on) has(name): the bot won the pact with that avatar; nil = every avatar its level allows (the
    -- same shape as the squad's xi.squad.avatarHas)
    local lvl, has = bot:getMainLvl(), nil
    if
        xi.bots and
        xi.bots.scrollsOn and
        xi.bots.scrollsOn() and
        xi.magic and
        type(xi.magic.spell) == 'table'
    then
        has = function(name)
            local sid = xi.magic.spell[name]
            return sid ~= nil and bot:hasSpell(sid)
        end
    end

    local okS, S = pcall(require, 'modules/custom/lua/squad_summoner')
    if okS and type(S) == 'table' and type(S.bestFor) == 'function' then
        local best = (target ~= nil and target:isAlive()) and S.bestFor(target, lvl, has) or nil
        if best ~= nil and xi.petId[best] ~= nil then
            return xi.petId[best], best
        end
    end

    local petId = data.avatarFor(lvl, has)
    return petId, data.avatarName(petId)
end

-- calls its pet now (target: the enemy, for a Summoner's choice). A Summoner pays the summon's MP and keeps SUMMON_MPP in
-- reserve. Returns true when the pet came out; false and a wait in seconds when it could not (nil: try again soon).
-- (2026-12-09, behaviour library) only for a bot the engine does not run (or one with no set): the engine's pet commands go
-- through the squad's own code (squad_pet_rule.lua)
local function callPet(bot, target)
    local job, lvl = bot:getMainJob(), bot:getMainLvl()
    local petId, cost
    if job == DRG then
        petId = xi.petId and xi.petId.WYVERN
    elseif job == BST then
        petId = data.jugFor(lvl)
    elseif job == SMN then
        if bot:getMaxMP() == 0 or bot:getMPP() < SUMMON_MPP then
            return false
        end

        local name
        petId, name = avatarFor(bot, target)
        local okC, mp = pcall(function()
            return GetSpell(xi.magic.spell[name]):getMPCost()
        end)

        cost = okC and tonumber(mp) or 0
        if bot:getMP() < cost then
            return false
        end
    elseif job == PUP then
        if not automatonReady(bot) then
            return false, 3600
        end

        petId = xi.petId and xi.petId.AUTOMATON
    end

    if not petId then
        return false
    end

    local ok, err = pcall(function()
        bot:spawnPet(petId)
    end)
    if not ok then
        print(string.format('[bots] %s could not call its pet (%s): %s', bot:getName(), tostring(petId), tostring(err)))
        return false, 3600
    end

    if cost ~= nil and cost > 0 then
        bot:delMP(cost)
    end

    return petOf(bot) ~= nil
end

-- (Gambits-only plan: pet behaviour wholly in Gambits) true while the engine runs this bot and something else decides its pet,
-- as for a squad mate: a Summoner the engine runs has the squad's Summoner (squad_summoner.lua, ticked by bots_party.lua
-- P.memberTick: its avatar, pacts, release between pulls and before resting, with or without a set); a Beastmaster, Dragoon
-- or Puppetmaster with any set has only the set's pet commands (SQUAD_PET_BYRULES, also when the set holds none: then it has
-- no pet), carried out by squad_pet_rule.lua as for a mate. Then this file calls, sends and tends nothing by itself.
function Pets.byRules(bot)
    if not bot:getGambitsEnabled() then
        return false
    end

    if bot:getMainJob() == SMN then
        return true
    end

    return bot:getLocalVar('SQUAD_HAS_SET') == 1 and bot:getLocalVar('SQUAD_PET_BYRULES') == 1
end

-- calls its pet when it has none (st: the table the fight keeps its timers in)
function Pets.ensure(bot, st, target)
    if not data or not Pets.hasPetJob(bot) or bot:isDead() or petOf(bot) then
        return
    end

    local t = now()
    if t < (st.petNext or 0) then
        return
    end

    st.petNext = t + RETRY
    st.petTarget = nil
    local _, wait = callPet(bot, target)
    if wait ~= nil then
        st.petNext = t + wait
    end
end

-- one fighting turn: the pet is out, it goes for the target, and the job's own pet actions
function Pets.fight(bot, st, target)
    if not data or not Pets.hasPetJob(bot) or not target then
        return
    end

    -- (Gambits-only plan) its Rule Set decides the pet (Pets.byRules): nothing of its own here. With a set the built-in Rage
    -- choice is gone too, as for a mate (squad.lua SQUAD_HAS_SET): the set's Blood Pact rules decide the pacts.
    if Pets.byRules(bot) then
        return
    end

    Pets.ensure(bot, st, target)
    local pet = petOf(bot)
    if not pet then
        return
    end

    local t = now()
    local tid = target:getID()
    -- (sent again every 10 s: a pet that was only just called may miss the first order)
    if st.petTarget ~= tid or t >= (st.petOrderAt or 0) then
        st.petTarget, st.petOrderAt = tid, t + 10
        pcall(function()
            bot:petAttack(target)
        end)
    end

    -- (a Summoner the engine runs never gets here: Pets.byRules; the squad's Summoner decides its pacts)
    local job = bot:getMainJob()
    if job == SMN and t >= (st.bpNext or 0) then
        st.bpNext = t + BP_EVERY
        local okId, pid = pcall(function()
            return pet:getPetID()
        end)
        local pact = okId and data.rageFor(pid, bot:getMainLvl()) or nil
        if pact and BotAbility then
            BotAbility(bot:getID(), pact, target)
        end
    elseif job == BST and t >= (st.tendNext or 0) then
        local okHp, hpp = pcall(function()
            return pet:getHPP()
        end)
        if okHp and hpp and hpp > 0 and hpp < 50 then
            st.tendNext = t + TEND_EVERY
            pcall(function()
                pet:addHP(math.floor(pet:getMaxHP() * 0.3))
            end)
        end
    end
end

-- resting: an avatar costs MP every tick, so a Summoner lets it go
function Pets.rest(bot, st)
    if bot:getMainJob() == SMN and petOf(bot) then
        pcall(function()
            bot:despawnPet()
        end)
        st.petNext, st.petTarget = 0, nil
    end
end

return Pets
