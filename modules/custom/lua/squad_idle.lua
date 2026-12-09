-----------------------------------
-- Squad IDLE (Jon + Deed, 2026-11-21): ONE switch that stops every squad mate.
--   !idle on    every mate: no engaging, following or range keeping (the engine reads SQUAD_IDLE, see trust_controller.cpp),
--               it lets go of the fight and its auto attack is off. New mates called while it is on are stopped too.
--   !idle off   everything back to Hurami's stock behavior
--   !idle       says which it is
-- What it does NOT touch: spells and abilities from Gambits (the per-mate switches decide those: !squad sw <slot> all off,
-- then dismiss and call again). Needs the xi_map.exe built with squad_idle_engine.patch; without it only the disengage and the
-- auto attack part work.
-- One init.txt line: custom/lua/squad_idle.lua
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('squad_idle')

SQUAD_IDLE_MOD = SQUAD_IDLE_MOD or {}
local I = SQUAD_IDLE_MOD
I.every = 2000 -- ms between passes while it is on

-- (2026-12-09, the member layer) every member here: your summoned mates and the bots of your party (bots.lua stops following,
-- engaging and keeping its range while SQUAD_IDLE is on, as trust_controller.cpp does for a mate). Before, only trusts.
-- Each entry: { rec = member record (kind 'mate' or 'bot'), entity = the entity }.
local function mates(player)
    return require('modules/custom/lua/squad_members').present(player)
end

local function apply(player, on)
    for _, member in ipairs(mates(player)) do
        local e = member.entity
        -- (2026-12-09) a bot stops itself on SQUAD_IDLE (bots.lua lets go of the fight, stops following); the auto attack and
        -- disengage calls are a trust's
        local trust = member.rec.kind == 'mate'
        if on then
            e:setLocalVar('SQUAD_IDLE', 1)
            if trust then
                pcall(function() e:setAutoAttackEnabled(false) end)
                if e:isEngaged() then
                    pcall(function() e:disengage() end)
                end
            end
        elseif e:getLocalVar('SQUAD_IDLE') ~= 0 then
            e:setLocalVar('SQUAD_IDLE', 0)
            -- (2026-12-08, audit A2) back to what the mate's own Attack setting says (!squad autoattack: on, off, or by its
            -- job), not always "on": a Black Mage or a mate with Attack off started to swing after !idle off
            if trust then
                local on = true
                pcall(function()
                    local sw = rawget(_G, 'SQUAD_SWITCHES')
                    if type(sw) == 'table' and type(sw.autoAttack) == 'function' then
                        on = sw.autoAttack(player:getCharVar('SQUAD_AUTOATK_' .. member.rec.id), e:getMainJob()) ~= false
                    end
                end)
                pcall(function() e:setAutoAttackEnabled(on) end)
            end
        end
    end
end

local function pass(player)
    if player == nil or player:getCharVar('SQUAD_IDLE_ALL') ~= 1 then
        return
    end

    player:setLocalVar('SQUAD_IDLE_RUN', os.time())
    apply(player, true)
    player:timer(I.every, pass)
end

-- (2026-11-21, Hurami) !idle on outlives a zone change: the check starts again when you arrive, so mates called back
-- after zoning are stopped too (the timestamp keeps it to one running check)
m:addOverride('xi.player.onGameIn', function(player, firstLogin, zoning)
    super(player, firstLogin, zoning)
    if player:getCharVar('SQUAD_IDLE_ALL') == 1 then
        player:timer(4000, function(playerArg)
            if playerArg ~= nil and os.time() - playerArg:getLocalVar('SQUAD_IDLE_RUN') > 3 then
                pass(playerArg)
            end
        end)
    end
end)

if xi ~= nil and xi.module ~= nil and xi.module.registerCommand ~= nil then
    pcall(function()
        local command = { cmdprops = { permission = 0, parameters = 's' } }
        command.onTrigger = function(player, arg)
            local word = string.lower(string.match(tostring(arg or ''), '^%s*(%S*)') or '')
            if word == 'on' then
                player:setCharVar('SQUAD_IDLE_ALL', 1)
                apply(player, true)
                player:timer(I.every, pass)
                player:printToPlayer('[idle] ON: the squad does nothing until you say !idle off')
            elseif word == 'off' then
                player:setCharVar('SQUAD_IDLE_ALL', 0)
                apply(player, false)
                player:printToPlayer('[idle] OFF: the squad acts as usual again')
            else
                player:printToPlayer('[idle] ' .. (player:getCharVar('SQUAD_IDLE_ALL') == 1 and 'ON' or 'off') .. '   (!idle on | !idle off)')
            end
        end

        xi.module.registerCommand('idle', command)
    end)
end

return m
