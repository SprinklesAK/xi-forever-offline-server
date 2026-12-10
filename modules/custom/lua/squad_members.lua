-----------------------------------
-- The member layer (unified gambits, 2026-12-09): one way for every squad and Gambits feature to find the members it
-- acts on. A member is one of
--   'mate'  a squad mate (its record from GetSquad; settings under its mate id)
--   'bot'   a bot player in the player's party (settings under its character id)
--   'me'    the player itself (settings under xi.squad.MEMBER_ID_ME)
-- Features ask this module instead of looking for trusts themselves (GetSquad, squadTrusts, SQUAD_ID scans,
-- getObjType() == TRUST), so a feature written for squad mates also reaches bots and the player. A feature that is
-- really for squad mates only (calling, gear, bags, ciphers, mounts ...) keeps its own code with the comment
-- "(mates only: <why>)", which the guard test (modules/custom/tests/test_member_layer.lua) accepts.
--
--   members.records(player)            every member: mates (squad order), then you, then the party's bots by character id
--   members.find(player, arg)          a member by slot number, mate name, bot name, bot character id, "me" or 99
--   members.bySettingsId(player, id)   the member whose settings live under this id
--   members.entity(player, rec)        the member's entity when it is here (one test of "here" for every kind), else nil
--   members.present(player)            { { rec = rec, entity = entity }, ... } for every member here
--   members.engineOn(entity)           true while the gambit engine runs it (a summoned mate always)
--   members.isSquadMember(entity)      plays by the squad's rules: a squad mate or an engine-run bot (never a player)
--   members.settingsId(player, entity) the id its settings live under (mate id, bot character id, MEMBER_ID_ME), else 0
--   members.here(player, opts)         the members here as entities (no database read): mates, bots, you with opts.me
--   members.hereById(player, id, opts) the member here whose settings live under id, else nil
--   members.whenApplied(player, rec)   when a changed setting reaches it, in words ('now', 'when it is called again' ...)
--   members.rebuild(player, rec)       a changed setting reaches it at once where it can (a bot: now); returns the words
--
-- The behaviour library (2026-12-09, phase 3): the squad's own Summoner, pet command, Puppetmaster and item code runs on the
-- member's own entity (a squad mate, or a bot of the party), so it asks the member's facts here instead of the trust's:
--   members.isCharacter(entity)        a bot or you (a character), not a squad mate: real items, real job abilities
--   members.idOf(entity)               the id its settings live under, from the entity alone (no player needed)
--   members.ownerOf(entity)            whose settings it plays by: a mate's master, a bot's party leader, you yourself
--   members.carried(entity)            a character's own main bag: { [itemId] = count } (nil for a mate)
--   members.useCarried(entity, itemId) a bot uses one such item from its own bag, as a player does: true when it did
-----------------------------------
xi = xi or {}
xi.squad = xi.squad or {}

local members = {}

-- the records of the player's squad mates (GetSquad), each as a member record
local function mateRecords(player)
    local out = {}
    local ok, squad = pcall(function()
        return GetSquad(player:getID())
    end)

    -- (the squad's own record, every field kept: slot, id, name, jobs, equip, race, face ... with the kind added)
    for _, mate in ipairs((ok and type(squad) == 'table') and squad or {}) do
        mate.kind = 'mate'
        out[#out + 1] = mate
    end

    return out
end

function members.records(player)
    local out = mateRecords(player)
    if type(xi.squad.extraMembers) ~= 'function' then
        return out
    end

    local ok, extra = pcall(xi.squad.extraMembers, player)
    for _, rec in ipairs(ok and extra or {}) do
        rec.kind = rec.me and 'me' or 'bot'
        out[#out + 1] = rec
    end

    return out
end

function members.find(player, arg)
    if arg == nil then
        return nil
    end

    local key = string.lower(tostring(arg))
    local number = tonumber(arg)
    for _, rec in ipairs(members.records(player)) do
        if
            (number ~= nil and rec.slot == number) or
            (rec.kind ~= 'me' and string.lower(rec.name or '') == key) or
            (rec.kind == 'me' and (key == 'me' or number == xi.squad.MEMBER_SLOT_ME))
        then
            return rec
        end
    end

    return nil
end

function members.bySettingsId(player, id)
    for _, rec in ipairs(members.records(player)) do
        if rec.id == id then
            return rec
        end
    end

    return nil
end

-- the one test of "here": a mate is here when it is summoned as the player's own (the master is the player, and in co-op
-- it is this player's mate); a bot when it is in the player's party and zone; the player always
-- (a record from older callers may carry the flags bot / me instead of kind)
function members.kindOf(rec)
    if rec.kind ~= nil then
        return rec.kind
    elseif rec.me then
        return 'me'
    elseif rec.bot then
        return 'bot'
    end

    return 'mate'
end

function members.entity(player, rec)
    if rec == nil then
        return nil
    end

    local kind = members.kindOf(rec)
    if kind == 'me' then
        return player
    end

    if kind == 'bot' then
        local ok, here = pcall(function()
            return rec.entity ~= nil and rec.entity:getZoneID() == player:getZoneID()
        end)

        return (ok and here) and rec.entity or nil
    end

    local okP, party = pcall(function()
        return player:getPartyWithTrusts()
    end)

    for _, member in pairs((okP and type(party) == 'table') and party or {}) do
        local okM, mine = pcall(function()
            local master = member:getMaster()
            return member:getObjType() == xi.objType.TRUST and member:getLocalVar('SQUAD_ID') == rec.id and
                master ~= nil and type(master) ~= 'number' and master:getID() == player:getID() and
                (type(xi.squad.mine) ~= 'function' or xi.squad.mine(player, member))
        end)

        if okM and mine then
            return member
        end
    end

    return nil
end

function members.present(player)
    local out = {}
    for _, rec in ipairs(members.records(player)) do
        local entity = members.kindOf(rec) ~= 'me' and members.entity(player, rec) or nil
        if entity ~= nil then
            out[#out + 1] = { rec = rec, entity = entity }
        end
    end

    return out
end

function members.engineOn(entity)
    if entity == nil then
        return false
    end

    local ok, on = pcall(function()
        return entity:getObjType() == xi.objType.TRUST or entity:getGambitsEnabled()
    end)

    return ok and on == true
end

function members.isSquadMember(entity)
    local ok, yes = pcall(function()
        return entity:playsBySquadRules()
    end)

    return ok and yes == true
end

-- (2026-12-09) the id the member's settings live under (SQUAD_POS_<id>, SQUAD_RANGE_<id> ...): a mate's mate id (a trust,
-- or the rule build's stand-in for a bot or you, which answers SQUAD_ID with the member id: gambits_member.lua M.proxy), the
-- player's MEMBER_ID_ME, a bot's character id; 0 for anyone else (a trust that is no squad mate)
function members.settingsId(player, entity)
    local ok, id = pcall(function()
        return entity:getLocalVar('SQUAD_ID')
    end)

    if ok and (id or 0) ~= 0 then
        return id
    end

    if player ~= nil and entity:getID() == player:getID() then
        return xi.squad.MEMBER_ID_ME or 0
    end

    if
        entity:getObjType() == xi.objType.PC and
        BotIsBot ~= nil and
        BotIsBot(entity:getID())
    then
        return entity:getID()
    end

    return 0
end

-- (2026-12-09) the members here, as entities, without reading the squad from the database (for ticks and loops): your
-- own squad mates that are out (co-op: only yours, xi.squad.mine), then the bots of your party in your zone, then you
-- when opts.me. opts.alive leaves out the fallen.
function members.here(player, opts)
    opts = opts or {}
    local out = {}
    local bots = {}
    local okP, party = pcall(function()
        return player:getPartyWithTrusts()
    end)

    for _, member in pairs((okP and type(party) == 'table') and party or {}) do
        local okK, kind = pcall(function()
            if member:getObjType() == xi.objType.TRUST then
                local own = member:getLocalVar('SQUAD_ID') > 0 and
                    (type(xi.squad.mine) ~= 'function' or xi.squad.mine(player, member))
                return own and 'mate' or nil
            end

            if
                member:getID() ~= player:getID() and
                BotIsBot ~= nil and
                BotIsBot(member:getID()) and
                member:getZoneID() == player:getZoneID()
            then
                return 'bot'
            end

            return nil
        end)

        local alive = not opts.alive or member:isAlive()
        if okK and kind == 'mate' and alive then
            out[#out + 1] = member
        elseif okK and kind == 'bot' and alive then
            bots[#bots + 1] = member
        end
    end

    for _, bot in ipairs(bots) do
        out[#out + 1] = bot
    end

    if opts.me and (not opts.alive or player:isAlive()) then
        out[#out + 1] = player
    end

    return out
end

-- (2026-12-09) the member here whose settings live under this id (members.settingsId), else nil
function members.hereById(player, id, opts)
    for _, entity in ipairs(members.here(player, opts)) do
        if members.settingsId(player, entity) == id then
            return entity
        end
    end

    return nil
end

-- when a changed setting reaches the member, as words for the chat and the editor
function members.whenApplied(player, rec)
    local kind = members.kindOf(rec)
    if kind == 'mate' then
        return 'when it is called again'
    end

    local entity = members.entity(player, rec)
    if kind == 'me' then
        return members.engineOn(entity) and 'in a few seconds' or 'when you turn !gambits on'
    end

    return entity ~= nil and 'now' or 'when it is back in your zone'
end

-- (2026-12-09) a changed setting reaches a bot at once: its rules are put in again now (bots_party.lua P.engineDrives, the
-- step its brain runs in a fight), not at its next fight; you take it at your next check (gambits_player.lua); a mate
-- when it is called again. Returns members.whenApplied's words.
function members.rebuild(player, rec)
    local entity = members.entity(player, rec)
    if members.kindOf(rec) == 'mate' or entity == nil then
        return members.whenApplied(player, rec)
    end

    entity:setLocalVar('GAMBIT_REBUILD', entity:getLocalVar('GAMBIT_REBUILD') + 1)
    if members.kindOf(rec) == 'bot' then
        local ok, P = pcall(require, 'modules/custom/lua/bots_party')
        if ok and type(P) == 'table' and type(P.engineDrives) == 'function' then
            pcall(P.engineDrives, entity, player)
        end
    end

    return members.whenApplied(player, rec)
end

-- (2026-12-09, behaviour library) a character member: a bot player of the party, or you with !gambits on. It has its own
-- bags and uses real job abilities; a squad mate (a trust) has neither.
function members.isCharacter(entity)
    local ok, yes = pcall(function()
        return entity:getObjType() == xi.objType.PC
    end)

    return ok and yes == true
end

-- the member's settings id from the entity alone (the engine's listeners and ticks hand over nothing else): a mate's mate id,
-- a bot's character id, xi.squad.MEMBER_ID_ME for you; 0 for anyone else
function members.idOf(entity)
    local ok, id = pcall(function()
        return entity:getLocalVar('SQUAD_ID')
    end)

    if ok and (id or 0) ~= 0 then
        return id
    end

    if not members.isCharacter(entity) then
        return 0
    end

    if BotIsBot ~= nil and BotIsBot(entity:getID()) then
        return entity:getID()
    end

    return xi.squad.MEMBER_ID_ME or 0
end

-- whose settings the member plays by (SQUAD_AVATAR_<id>, SQUAD_SMN_<id> ... live on that character): a mate's master; a bot's
-- party leader while the gambit engine runs it (bots_party.lua keeps the leader's id in GAMBIT_LEADER; a bot hunting alone
-- is its own leader); you for yourself. nil when there is none.
function members.ownerOf(entity)
    if not members.isCharacter(entity) then
        local ok, master = pcall(function()
            return entity:getMaster()
        end)

        return ok and master or nil
    end

    if BotIsBot == nil or not BotIsBot(entity:getID()) then
        return entity
    end

    local leaderId = entity:getLocalVar('GAMBIT_LEADER')
    if leaderId == 0 then
        return nil
    end

    if leaderId == entity:getID() then
        return entity
    end

    local ok, leader = pcall(GetPlayerByID, leaderId)
    return ok and leader or nil
end

-- a character's own main bag: { [itemId] = count }; nil for a squad mate (its items are the squad's stock)
function members.carried(entity)
    if not members.isCharacter(entity) then
        return nil
    end

    local out = {}
    local ok, items = pcall(function()
        return entity:getItems(xi.inv.INVENTORY)
    end)

    for _, item in ipairs((ok and items) or {}) do
        local okI, id, count = pcall(function()
            return item:getID(), item:getQuantity()
        end)

        if okI and id ~= nil then
            out[id] = (out[id] or 0) + math.max(1, tonumber(count) or 1)
        end
    end

    return out
end

members.ITEM_GAP = 5 -- seconds between two item uses of a bot: a character's item use takes a moment, a mate's is at once

-- a bot uses one of this item from its own main bag (BotUseItem: the client's item-use packet, the item's own script runs and
-- one is gone). One at a time (members.ITEM_GAP), or a second Echo Drops went before the first had worked. You (the
-- player) never: an item you use is your own choice. true when used, else false and why.
function members.useCarried(entity, itemId)
    if
        not members.isCharacter(entity) or
        BotIsBot == nil or
        not BotIsBot(entity:getID()) or
        type(BotUseItem) ~= 'function'
    then
        return false, 'notbot'
    end

    -- (2026-12-09, live test: a juice "drunk" in the middle of the bot's own Thunder stayed in its bag) the server refuses an
    -- item while its user casts, and BotUseItem only sends the packet: not now, the next tick asks again
    if
        GetSystemTime() - entity:getLocalVar('GAMBIT_ITEM_AT') < members.ITEM_GAP or
        (xi.bots ~= nil and xi.bots.isCasting ~= nil and xi.bots.isCasting(entity))
    then
        return false, 'busy'
    end

    local ok, items = pcall(function()
        return entity:getItems(xi.inv.INVENTORY)
    end)

    for _, item in ipairs((ok and items) or {}) do
        local okI, id, slot = pcall(function()
            return item:getID(), item:getSlotID()
        end)

        if okI and id == itemId and slot ~= nil then
            local used = BotUseItem(entity:getID(), xi.inv.INVENTORY, slot) == true
            if used then
                entity:setLocalVar('GAMBIT_ITEM_AT', GetSystemTime())
            end

            return used, used and nil or 'refused'
        end
    end

    return false, 'none'
end

members.USE_CHECK_MS = 2000 -- how long after a bot's item packet its bag is looked at again (members.whenUsed)

-- (2026-12-09 review) BotUseItem only sends the item-use packet: a cast, a hit or a move can still stop the use. What a caller
-- says about it ("*uses Echo Drops* (2 left)") waits USE_CHECK_MS, then the bot is found again by id and tell(bot, owner, left)
-- runs only when one item fewer is in its bag (left: how many it has now; owner: members.ownerOf, found again too). The
-- engine's own answer (SQUAD_ITEM_USED) is the started use, as a cast that started counts for a spell rule.
function members.whenUsed(entity, itemId, before, tell)
    local id = entity:getID()
    entity:timer(members.USE_CHECK_MS, function()
        local bot = GetPlayerByID(id)
        if bot == nil then
            return
        end

        local left = (members.carried(bot) or {})[itemId] or 0
        local owner = members.ownerOf(bot)
        if left < before and owner ~= nil then
            tell(bot, owner, left)
        end
    end)
end

xi.squad.members = members
return members
