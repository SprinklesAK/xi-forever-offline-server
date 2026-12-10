-----------------------------------
-- Level cap from finished Limit Break quests (2026-12-09, Khiyo: "Stuck on LB2")
-----------------------------------
-- A character brought in from another server (Phoenix) can arrive with its Limit Break quests completed in the quest
-- log but its level cap still at an earlier step: Khiyo had Atop the Highest Mountains done and was capped at 55,
-- and Maat had nothing left to give.
-- At log in the cap is raised to what the highest completed Limit Break quest gives. It is never lowered, and the
-- server's MAX_LEVEL still limits it.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('level_cap_fix')

local function steps()
    local q = xi.quest.id.jeuno
    return {
        { q.IN_DEFIANT_CHALLENGE,        55 },
        { q.ATOP_THE_HIGHEST_MOUNTAINS,  60 },
        { q.WHENCE_BLOWS_THE_WIND,       65 },
        { q.RIDING_ON_THE_CLOUDS,        70 },
        { q.SHATTERING_STARS,            75 },
        { q.NEW_WORLDS_AWAIT,            80 },
        { q.EXPANDING_HORIZONS,          85 },
        { q.BEYOND_THE_STARS,            90 },
        { q.DORMANT_POWERS_DISLODGED,    95 },
        { q.BEYOND_INFINITY,             99 },
    }
end

local function fix(player)
    if not player or player:getObjType() ~= xi.objType.PC then
        return
    end

    if BotIsBot and BotIsBot(player:getID()) then
        return
    end

    local want = 0
    for _, s in ipairs(steps()) do
        if s[1] ~= nil and player:getQuestStatus(xi.questLog.JEUNO, s[1]) == xi.questStatus.QUEST_COMPLETED then
            want = math.max(want, s[2])
        end
    end

    local max = (xi.settings.main and xi.settings.main.MAX_LEVEL) or 99
    want = math.min(want, max)
    local cap = player:getLevelCap()
    if want > cap then
        player:setLevelCap(want)
        player:printToPlayer(string.format('Your level cap is now %d (your completed Limit Break quests).', want), xi.msg.channel.SYSTEM_3)
    end
end

m:addOverride('xi.player.onGameIn', function(player, firstLogin, zoning)
    super(player, firstLogin, zoning)
    if zoning then
        return
    end

    local ok, err = pcall(fix, player)
    if not ok then
        print('[level_cap_fix] ' .. tostring(err))
    end
end)

return m
