-----------------------------------
-- ID: 17031
-- Shell Scepter
-- Enchantment: 60Min, Costume - one of four crabs
-- (2026-12-10, XI: Forever Offline: the item had no script, so using it said "Unable to use item")
-----------------------------------
---@type TItem
local itemObject = {}

local crabs = { 356, 357, 358, 360 }

itemObject.onItemCheck = function(target, item, caster)
    if not target:canUseMisc(xi.zoneMisc.COSTUME) then
        return xi.msg.basic.CANT_BE_USED_IN_AREA
    end

    return 0
end

itemObject.onItemUse = function(target, user)
    target:addStatusEffect(xi.effect.COSTUME, { power = crabs[math.random(1, #crabs)], duration = 3600, origin = user })
end

return itemObject
