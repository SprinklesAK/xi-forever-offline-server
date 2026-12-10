-----------------------------------
-- XI: Forever Offline: squad mates' hits count for Brigandish Blade (2026-12-09, Albe; Hurami: "can't we fix it so squad
-- mates' hits count for that")
--
-- Brigandish Blade (Ve'Lugannon Palace) stops taking damage at 1% HP until a hit from the Buccaneer's Knife lands: the
-- knife's added effect (scripts/globals/additional_effects.lua, nmSpecificConfigs) lifts the guard. A squad mate's
-- weapons are stand-ins in combat (the right stats, not the item itself), so its hits never set that off, and a squad
-- wearing the knife could not finish the Blade.
-- Here: while the Blade is guarding at 1%, a squad mate of yours that wears the Buccaneer's Knife (main or sub hand,
-- its current job's outfit) and is fighting the Blade within melee reach lifts the guard, the same way your own hit
-- would. Checked every 2 seconds. Nothing else about the fight changes.
-----------------------------------
require('modules/module_utils')
require('scripts/globals/additional_effects')
-----------------------------------
local m = Module:new('squad_nm_weapons')

local KNIFE = xi.item.BUCCANEERS_KNIFE
local REACH = 6

-- does this squad mate (a trust entity) have the knife in its main or sub hand for its current job?
local function wearsKnife(owner, trust)
    local getSquad = rawget(_G, 'GetSquad')
    if type(getSquad) ~= 'function' then
        return false
    end

    local squadId = trust:getLocalVar('SQUAD_ID')
    for _, mate in ipairs(getSquad(owner:getID()) or {}) do
        if mate.id == squadId then
            local worn = (mate.equip or {})[trust:getMainJob()] or {}
            return worn[xi.slot.MAIN] == KNIFE or worn[xi.slot.SUB] == KNIFE
        end
    end

    return false
end

-- the player whose squad is in this fight: the target itself, or the master of a squad mate
local function ownerOf(entity)
    if entity == nil then
        return nil
    end

    if entity:getObjType() == xi.objType.PC then
        return entity
    end

    if entity:getObjType() == xi.objType.TRUST then
        local master = entity:getMaster()
        if master and master:getObjType() == xi.objType.PC then
            return master
        end
    end

    return nil
end

m:addOverride('xi.zones.VeLugannon_Palace.mobs.Brigandish_Blade.onMobFight', function(mob, target)
    super(mob, target)

    if mob:getLocalVar('killable') ~= 0 or mob:getMod(xi.mod.UDMGPHYS) ~= -10000 then
        return                                   -- not guarding (above 1%, or the guard is already gone)
    end

    local now = os.time()
    if now < mob:getLocalVar('squadKnifeNext') then
        return
    end

    mob:setLocalVar('squadKnifeNext', now + 2)

    local owner = ownerOf(target)
    if owner == nil or not (xi.squad and xi.squad.activeMates) then
        return
    end

    local config = xi.additionalEffect and xi.additionalEffect.nmSpecificConfigs and xi.additionalEffect.nmSpecificConfigs['Brigandish_Blade']
    if config == nil or config.specialAction == nil then
        return
    end

    local ok, mates = pcall(xi.squad.activeMates, owner)
    if not ok or type(mates) ~= 'table' then
        return
    end

    for _, entry in ipairs(mates) do
        local mate = entry.mate
        local fighting = mate:getTarget()
        if
            fighting and fighting:getID() == mob:getID() and
            mate:checkDistance(mob) <= REACH and
            wearsKnife(owner, mate)
        then
            config.specialAction(mob)
            owner:printToPlayer(string.format("%s's Buccaneer's Knife breaks through Brigandish Blade's guard!",
                mate:getPacketName()), xi.msg.channel.SYSTEM_3)
            return
        end
    end
end)

return m
