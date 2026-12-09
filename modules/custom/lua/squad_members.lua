-----------------------------------
-- The member layer (unified gambits, 2026-12-09): one way for every squad and Gambits feature to find the members it
-- acts on. A member is one of
--   'mate'  a squad mate (its record from GetSquad; settings under its mate id)
--   'bot'   a bot player in the player's party (settings under its character id)
--   'me'    the player itself (settings under xi.squad.MEMBER_ID_ME)
-- Features ask this module instead of looking for trusts themselves (GetSquad, squadTrusts, SQUAD_ID scans,
-- getObjType() == TRUST), so a feature written for squad mates also reaches bots and the player. A feature that is
-- really for squad mates only (calling, gear, bags, ciphers, mounts ...) keeps its own code with the comment
-- "(mates only)", which the guard test (modules/custom/tests/test_member_layer.lua) accepts.
--
--   members.records(player)            every member: mates (squad order), then you, then the party's bots by character id
--   members.find(player, arg)          a member by slot number, mate name, bot name, bot character id, "me" or 99
--   members.bySettingsId(player, id)   the member whose settings live under this id
--   members.entity(player, rec)        the member's entity when it is here (one test of "here" for every kind), else nil
--   members.present(player)            { { rec = rec, entity = entity }, ... } for every member here
--   members.engineOn(entity)           true while the gambit engine runs it (a summoned mate always)
--   members.isSquadMember(entity)      plays by the squad's rules: a squad mate or an engine-run bot (never a player)
--   members.whenApplied(player, rec)   when a changed setting reaches it, in words ('now', 'when it is called again' ...)
--   members.rebuild(player, rec)       a changed setting reaches it at once where it can (a bot: now); returns the words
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

xi.squad.members = members
return members
