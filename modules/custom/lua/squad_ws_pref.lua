-----------------------------------
-- A squad mate's preferred weapon skills (XI: Forever Offline, 2026-12-09; Discord blitz: Weapon Skill Priority List).
--
-- One ordered list per squad mate AND main job, at most P.MAX weapon skills. With a list, the mate's weapon skill rules
-- ("Best") choose only among the listed ones (the owner: the list is a limit):
--   a skillchain is open   the listed one that makes the best chain; with several equal, the one highest in the list
--   nothing to close       the first of the list the mate can use
-- When the mate can use NONE of the listed ones now (its weapon, its level), the list is not applied: it chooses among
-- all its weapon skills, as without a list (the owner: "it should still use a weapon skill").
--
-- The map server does the narrowing (squad.cpp SquadPreferWeaponSkills: the mate's weapon skill list is rebuilt for the
-- weapon it holds and cut down to the listed ones, the most preferred last, which is where the engine's ties and its
-- opening pick fall). Stored on the player, one char var per place: SQUAD_WSP_<mate id>_<job id>_<1..MAX> = weapon skill id.
-- This file defines no globals; squad.lua and gambits_squad.lua load it with require.
-----------------------------------
local P = {}

P.MAX = 6

function P.varName(mateId, job, place)
    return string.format('SQUAD_WSP_%d_%d_%d', tonumber(mateId) or 0, tonumber(job) or 0, place)
end

function P.engineReady()
    return type(rawget(_G, 'SquadPreferWeaponSkills')) == 'function'
end

-- the stored list, in order: { id, id, ... }
function P.get(player, mateId, job)
    local list = {}
    for place = 1, P.MAX do
        local id = tonumber(player:getCharVar(P.varName(mateId, job, place))) or 0
        if id > 0 then
            list[#list + 1] = id
        end
    end

    return list
end

local known = nil
-- is this id a weapon skill the game has (xi.weaponskill)?
function P.known(id)
    if known == nil then
        known = {}
        for _, value in pairs(type(xi) == 'table' and type(xi.weaponskill) == 'table' and xi.weaponskill or {}) do
            if type(value) == 'number' then
                known[value] = true
            end
        end
    end

    return known[id] == true
end

local names = nil
-- the weapon skill's name as xi.weaponskill has it (RAGING_AXE), or the id as text
function P.name(id)
    if names == nil then
        names = {}
        for name, value in pairs(type(xi) == 'table' and type(xi.weaponskill) == 'table' and xi.weaponskill or {}) do
            if type(value) == 'number' and type(name) == 'string' and string.match(name, '^[%w_]+$') ~= nil then
                names[value] = name
            end
        end
    end

    return names[id] or string.format('WS_%d', id)
end

-- nil when the list is fine, else why not
function P.problem(ids)
    if type(ids) ~= 'table' or #ids > P.MAX then
        return string.format('a list holds at most %d weapon skills', P.MAX)
    end

    local seen = {}
    for _, id in ipairs(ids) do
        if type(id) ~= 'number' or id ~= math.floor(id) or id < 1 or id > 65535 or not P.known(id) then
            return 'not a weapon skill: ' .. tostring(id)
        elseif seen[id] then
            return 'a weapon skill is in the list twice'
        end

        seen[id] = true
    end

    return nil
end

-- stores the list (an empty one clears it). true, or false + why
function P.set(player, mateId, job, ids)
    local why = P.problem(ids)
    if why ~= nil then
        return false, why
    end

    for place = 1, P.MAX do
        local id = ids[place] or 0
        if (tonumber(player:getCharVar(P.varName(mateId, job, place))) or 0) ~= id then
            player:setCharVar(P.varName(mateId, job, place), id)
        end
    end

    return true
end

-- Puts the stored list on a called mate (when its rules are put in, and when the list is saved while it is out).
-- Returns used, listed: how many of the listed weapon skills it can use now (0 = the list is not applied), and how many
-- are listed. The mate remembers both (local vars SQUAD_WSP_USED / SQUAD_WSP_LISTED) for the editor.
function P.apply(player, trust, mateId, job)
    local ids = P.get(player, mateId, job)
    local used = 0
    if P.engineReady() then
        -- (also with an empty list: the mate's full list for the weapon it holds now is built again, so a list that was
        --  taken away stops narrowing at once)
        local ok, n = pcall(SquadPreferWeaponSkills, trust, ids)
        used = ok and tonumber(n) or 0
    end

    trust:setLocalVar('SQUAD_WSP_USED', used)
    trust:setLocalVar('SQUAD_WSP_LISTED', #ids)
    return used, #ids
end

return P
