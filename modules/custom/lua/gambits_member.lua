-----------------------------------
-- Unified gambits (2026-12-05): put a squad mate's rules into another member's gambit engine - a bot player in a real
-- player's party (bots_party.lua), or the player (gambits_player.lua, !gambits). The C++ engine is the squad mates' own
-- (CGambitsContainer, run for a character by CGambitCharController); the rules come from squad.lua's own rule build
-- (squadSpawn, exported as xi.squad.spawnRules), so a rule behaves the same on a squad mate, a bot and the player.
-----------------------------------
local M = {}

xi = xi or {}
xi.squad = xi.squad or {}

-- (moved from squad.lua, review #68 S5)
-- the record a gambit-engine member stands as in the squad's settings commands and the Gambits editor: a bot player of the
-- party (editor slot = its character id, 16000000 and up) or the player (slot 99, "me"); a bot's settings live under its
-- character id, as a mate's under its mate id. The player's own settings live under MEMBER_ID_ME: squad_mate ids are a
-- global auto-increment from 1, and so are player character ids, so the player's id would name a mate's settings.
xi.squad.MEMBER_SLOT_ME   = 99
xi.squad.MEMBER_SLOT_BOTS = 100
xi.squad.MEMBER_ID_ME     = 2000000000
xi.squad.memberId = function(entity, player)
    if player ~= nil and entity:getID() == player:getID() then
        return xi.squad.MEMBER_ID_ME
    end

    return entity:getID()
end

xi.squad.memberRecord = function(entity, slot, isMe) -- (a field: squad.lua is at the local limit)
    local jobs = { [entity:getMainJob()] = { level = entity:getMainLvl(), exp = 0 } }
    if entity:getSubJob() ~= 0 then
        jobs[entity:getSubJob()] = { level = entity:getSubLvl(), exp = 0 }
    end

    return
    {
        id = isMe and xi.squad.MEMBER_ID_ME or entity:getID(), slot = slot, name = entity:getName(),
        mjob = entity:getMainJob(), sjob = entity:getSubJob(), jobs = jobs, bot = not isMe, me = isMe, entity = entity,
    }
end

-- the bot players of the player's party and the player: { record, ... } (the Gambits editor lists them after the mates)
-- (2026-12-07, manual test: "!squad ruleset 104 7" stored nothing) every bot of the party is listed, in any zone and whether
-- its engine runs now or not (its settings live under its character id, so they can be changed while it is away). A bot's
-- slot is its character id: unique, never reused and the same in every session, so the editor's slot always names the
-- same bot (a numbered slot moved when another bot zoned or joined, and a freed number could name a newcomer).
xi.squad.extraMembers = function(player)
    local out = { xi.squad.memberRecord(player, xi.squad.MEMBER_SLOT_ME, true) }
    local bots = {}
    for _, m in pairs(player:getParty() or {}) do
        -- (bots only: another real character's id could name a mate's settings, and its engine reads its own as "me")
        if m:getID() ~= player:getID() and BotIsBot and BotIsBot(m:getID()) then
            bots[#bots + 1] = m
        end
    end

    table.sort(bots, function(a, b)
        return a:getID() < b:getID()
    end)

    for _, m in ipairs(bots) do
        out[#out + 1] = xi.squad.memberRecord(m, m:getID(), false)
    end

    return out
end

-- a bot of the party (its name or its slot, the character id), or the player ("me" or slot 99), as such a record; nil otherwise
xi.squad.botMember = function(player, name)
    if type(name) ~= 'string' and type(name) ~= 'number' then
        return nil
    end

    local key = string.lower(tostring(name))
    for _, rec in ipairs(xi.squad.extraMembers(player)) do
        if
            tostring(rec.slot) == key or (not rec.me and string.lower(rec.name) == key) or (rec.me and key == 'me')
        then
            return rec
        end
    end

    return nil
end

-- a command named a bot (its slot, the character id) that is not in the player's party: says so, and true (nothing is stored)
xi.squad.botAway = function(player, arg)
    local id = tonumber(arg or '')
    if
        id == nil or
        id < xi.squad.MEMBER_SLOT_BOTS or
        not (BotIsBot and BotIsBot(id)) or
        xi.squad.botMember(player, id) ~= nil
    then
        return false
    end

    player:printToPlayer(string.format('[Squad] That bot (%d) is not in your party: nothing was changed.', id), xi.msg.channel.SYSTEM_3)
    return true
end

-- The stand-in squad.lua's rule build (xi.squad.spawnRules = squadSpawn) works on: it answers like a squad mate of `leader`
-- (getMaster = the player, SQUAD_ID = its member id (M.memberId), so the player's squad settings for it - SQUAD_AI_<id>, SQUAD_SW_<id>,
-- SQUAD_RS_<id>_<job>, SQUAD_POS_<id> ... - apply as they do to a mate) and passes the rules and settings to the bot.
-- What only a trust has (mob mods, auto attack, listeners) is kept on the stand-in (`tuning`), never put on the bot; nothing
-- that changes the bot's own stats goes through.
local FORWARD =
{
    'getMainJob', 'getSubJob', 'getMainLvl', 'getSubLvl', 'getID', 'getName', 'getZoneID', 'isAlive', 'getPos', 'hasSpell',
    'getWeaponSkillType', 'addGambit', 'removeAllGambits', 'removeGambit', 'setTrustTPSkillSettings', 'getHP', 'getMaxHP',
    'getMP', 'getMaxMP', 'hasStatusEffect', 'isEngaged', 'getTarget', 'checkDistance', 'getAllegiance', 'getTP', 'getHPP', 'getMPP',
    'getPacketName',
}

-- the id the player's squad settings for member live under: its character id, or xi.squad.MEMBER_ID_ME for the player itself
-- (a player's character id can equal a mate's id); the character id when squad.lua is older
function M.memberId(member, leader)
    if type(xi.squad.memberId) == 'function' then
        return xi.squad.memberId(member, leader)
    end

    return member:getID()
end

function M.proxy(bot, leader)
    local id = M.memberId(bot, leader)
    -- meritOwner: whose merits decide its merit abilities (squad_ability_rules.lua A.ownerOf): the character itself, not
    -- the leader getMaster answers with (2026-12-09 audit: a bot's merit abilities were judged by the player's merits)
    local proxy = { tuning = { mobMods = {} }, meritOwner = bot }
    for _, name in ipairs(FORWARD) do
        proxy[name] = function(_, ...)
            return bot[name](bot, ...)
        end
    end

    function proxy:getMaster()
        return leader
    end

    function proxy:getLocalVar(key)
        if key == 'SQUAD_ID' then
            return id
        end

        return bot:getLocalVar(key)
    end

    function proxy:setLocalVar(key, value)
        -- (Gambits-only plan: roles only in Gambits) the party role chosen in Gambits is the bot's role, "by job" (0) too:
        -- there is no second role from !bots set any more
        if key == 'SQUAD_ID' then
            return
        end

        bot:setLocalVar(key, value)
    end

    function proxy:setMobMod(mod, value)
        self.tuning.mobMods[mod] = value
    end

    function proxy:getMobMod(mod)
        return self.tuning.mobMods[mod] or 0
    end

    function proxy:setAutoAttackEnabled(on)
        self.tuning.autoAttack = on
    end

    -- (2026-12-06) a squad mate's stat tuning (a Black Mage's stance: magic attack and accuracy, haste; a meal's stats): a
    -- character's stats come from its job, gear and real food, so this stays on the stand-in (intended, not reported)
    function proxy:addMod(mod, value)
        self.tuning.mods = self.tuning.mods or {}
        self.tuning.mods[mod] = (self.tuning.mods[mod] or 0) + value
    end

    function proxy:delMod(mod, value)
        self.tuning.mods = self.tuning.mods or {}
        self.tuning.mods[mod] = (self.tuning.mods[mod] or 0) - value
    end

    function proxy:timer(ms, fn)
        bot:timer(ms, function()
            fn(proxy)
        end)
    end

    -- (2026-12-06, parity audit gaps 3 and 7) the rule build's listeners: the engine asks a member to use an item or a Blood
    -- Pact or a pet command through them (SQUAD_ITEM_REQUEST, SQUAD_PACT_REQUEST, SQUAD_PET_REQUEST). A bot answers with its
    -- own handler (M.BOT_LISTENERS): a real item from its own bags, a pact of its own avatar, its own pet. Any other listener is reported (M.unsupported), never dropped
    -- without a word.
    function proxy:addListener(event, name, fn)
        -- (2026-12-06 review) the player's own gambits (!gambits): the bot handlers would swap a real Summoner's avatar for
        -- free and BotUseItem refuses a player; a player's Use item and Blood Pact rules stay their own (no action), as before
        if not (type(BotIsBot) == 'function' and BotIsBot(bot:getID())) then
            return
        end

        local handler = M.BOT_LISTENERS[event]
        if handler == nil then
            M.unsupported(string.format('listener %s', tostring(event)))
            return
        end

        bot:removeListener(name)
        bot:addListener(event, name, handler)
    end

    -- (2026-12-06) a call the build makes that this stand-in does not know: reported once per name (map-server.log), then a
    -- no-op, so the build still finishes. A new squad feature that needs a member call shows up here instead of failing silently.
    setmetatable(proxy, { __index = function(_, key)
        M.unsupported(string.format('method %s', tostring(key)))
        return function()
            return 0
        end
    end })

    return proxy
end

local told = {}
function M.unsupported(what)
    if told[what] then
        return
    end

    told[what] = true
    print(string.format('[gambits] the squad rule build asked a bot member for %s, which the bot stand-in does not support (gambits_member.lua)', what))
end

-- an item of that id in the bot's main bag: its slot, or nil
local function itemSlot(bot, itemId)
    local ok, items = pcall(function()
        return bot:getItems(xi.inv.INVENTORY)
    end)

    for _, item in ipairs((ok and items) or {}) do
        local okI, id, slot = pcall(function()
            return item:getID(), item:getSlotID()
        end)

        if okI and id == itemId and slot then
            return slot
        end
    end

    return nil
end

M.ITEM_GAP = 5 -- seconds between two item uses of a bot's "Use item" rules

M.BOT_LISTENERS =
{
    -- "Use item" (squad_item_rule.lua for a mate): a bot uses the item from its own bag, as a player does, when it would do
    -- something now (the same test as for a mate: a status it cures is on, HP / MP missing, no Refresh yet)
    SQUAD_ITEM_REQUEST = function(bot, itemId)
        local used = false
        pcall(function()
            local itemRule = require('modules/custom/lua/squad_item_rule')
            if not itemRule.useful(bot, itemId) then
                return
            end

            -- (a character's item use takes a moment, a squad mate's is at once: one use at a time, or a second Echo Drops
            -- went before the first one had worked)
            if os.time() - bot:getLocalVar('GAMBIT_ITEM_AT') < M.ITEM_GAP then
                return
            end

            local slot = itemSlot(bot, itemId)
            if slot and type(BotUseItem) == 'function' then
                used = BotUseItem(bot:getID(), xi.inv.INVENTORY, slot) == true
                if used then
                    bot:setLocalVar('GAMBIT_ITEM_AT', os.time())
                end
            end
        end)

        bot:setLocalVar('SQUAD_ITEM_USED', used and 1 or 0)
    end,

    -- a Blood Pact rule: the bot's avatar uses the pact when it is the pact's avatar and the pact is ready. Another avatar
    -- out: it calls the pact's avatar instead (as a squad Summoner switches, squad_summoner.lua; a bot calls its pets the
    -- way bots_pets.lua does), when it may (its level; with "Spells from scrolls" on, only an avatar it has the pact of),
    -- and the pact goes on the next pass. No avatar out: the rule waits (bots_pets.lua calls one).
    SQUAD_PACT_REQUEST = function(bot, aim, abilityId)
        local accepted = false
        pcall(function()
            local pet = bot:getPet()
            if pet == nil or type(BotAbility) ~= 'function' then
                return
            end

            local S = require('modules/custom/lua/squad_summoner')
            local avatar
            for name, entry in pairs(S.PACTS) do
                if xi.jobAbility[name] == abilityId then
                    avatar = entry[1]
                end
            end

            if avatar and string.upper(pet:getName()) ~= avatar then
                -- (2026-12-06 review) at most one swap every 30 s: two pact rules for two avatars must not swap back and forth
                if os.time() < bot:getLocalVar('BOT_PACT_SWAP_AT') then
                    return
                end

                bot:setLocalVar('BOT_PACT_SWAP_AT', os.time() + 30)
                local spell = xi.magic.spell[avatar]
                local scrolls = xi.bots and xi.bots.scrollsOn and xi.bots.scrollsOn()
                if
                    xi.petId[avatar] and
                    spell and
                    (not scrolls or bot:hasSpell(spell)) and
                    (GetSpell(spell):getLevel(xi.job.SMN) or 255) <= bot:getMainLvl()
                then
                    bot:despawnPet()
                    bot:spawnPet(xi.petId[avatar])
                end

                return
            end

            if bot:hasRecast(xi.recast.ABILITY, GetAbility(abilityId):getRecastID()) then
                return
            end

            accepted = BotAbility(bot:getID(), abilityId, aim) == true
        end)

        bot:setLocalVar('SQUAD_PACT_ACCEPTED', accepted and 1 or 0)
    end,

    -- (Gambits-only plan) a pet command rule (Call, Fight, Heel, Reward, Repair, Release, Maneuver; squad_pet_rule.lua for a
    -- mate): the bot does it with its own pet (bots_pets.lua Pets.command) and answers at once in SQUAD_PET_DONE
    SQUAD_PET_REQUEST = function(bot, command)
        local ok, done = pcall(function()
            return require('modules/custom/lua/bots_pets').command(bot, command)
        end)

        if not ok then
            print(string.format('[gambits] %s: pet command failed: %s', bot:getName(), tostring(done)))
        end

        bot:setLocalVar('SQUAD_PET_DONE', (ok and done == true) and 1 or 0)
    end,
}

-- what the squad's rule builders put the rules into when squad.lua has no spawnRules (an older squad.lua): this bot's engine
function M.target(bot)
    local into = {}
    function into:addGambit(target, condition, action, retry)
        return bot:addGambit(target, condition, action, retry)
    end

    function into:setTrustTPSkillSettings(trigger, select, value)
        bot:setTrustTPSkillSettings(trigger, select, value)
    end

    setmetatable(into, { __index = function()
        return function()
            return 0
        end
    end })

    return into
end

-- the player's squad settings for this bot that the rule build reads: a change puts the rules in again
function M.settingsKey(leader, bot)
    local id = M.memberId(bot, leader)
    local okR, R = pcall(require, 'modules/custom/lua/squad_rulesets')
    R = okR and type(R) == 'table' and R or nil
    local rs = R and tonumber(leader:getCharVar(R.varName(id, bot:getMainJob()))) or 0
    local vars = xi.squad.MEMBER_SETTING_VARS or {} -- (squad.lua: the list the rule build reads, kept next to it)
    -- (GAMBIT_REBUILD: !squad reapply / the editor's Apply now for this member)
    local parts = { tostring(rs), tostring(bot:getLocalVar('GAMBIT_REBUILD')) }
    for _, prefix in ipairs(vars) do
        parts[#parts + 1] = tostring(tonumber(leader:getCharVar(prefix .. id)) or 0)
    end

    return table.concat(parts, ':')
end

-- (re)build the rules in member's engine: the squad's own rule build with member answering as a squad mate of leader
-- (memberId = its own character id); the job profile alone when squad.lua is older (no spawnRules). Returns true when built.
function M.install(member, leader)
    member:removeAllGambits()
    member:setTrustTPSkillSettings(ai.tp.ASAP, ai.s.HIGHEST, 0) -- (a weapon skill at 1000 TP, as before, unless the rules say more)
    local ok, err = pcall(function()
        if type(xi.squad.spawnRules) == 'function' then
            local proxy = M.proxy(member, leader)
            local count = 0
            local add = proxy.addGambit
            proxy.addGambit = function(self, ...)
                count = count + 1
                return add(self, ...)
            end

            xi.squad.spawnRules(proxy)
            -- (roadmap M4) the combat distance the build chose, as a squad mate's TRUST_DISTANCE (+100 so a negative movement
            -- type fits; 0 = none chosen): bots_party.lua places the bot by it
            local dist = proxy.tuning.mobMods[xi.mobMod.TRUST_DISTANCE]
            member:setLocalVar('GAMBIT_DIST', dist ~= nil and dist + 100 or 0)
            if member:getLocalVar('GAMBIT_TRACE') ~= 0 then
                print(string.format('[gambits] %s: %d rules put in (job %d, level %d)', member:getName(), count, member:getMainJob(), member:getMainLvl()))
            end

            return
        end

        xi.squad.profileFor(member:getMainJob(), member:getMainLvl(), member:getSubJob(), member:getSubLvl(), M.target(member))
    end)

    if not ok then
        print(string.format('[gambits] rules for %s failed: %s', member:getName(), tostring(err)))
    end

    return ok
end

return M
