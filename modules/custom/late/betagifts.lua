-----------------------------------
-- XI: Forever Offline: the beta testers' Forever gifts (2026-11-27)
-- The gifts: the Forever Beta Shirt (25725), the Forever Patch (23867), the Forever Track Pants (23868) and the Forever
-- Gloves (23869). Each one's own file (custom/lua/forever_*.lua) still gives it once: in the bags of a new character,
-- in the delivery box of one that already exists. This file adds two things:
--
-- 1. !betagifts (the user: "a command like betagifts ... so players can spawn these any time, even non-GM, like a
--    starting gear command") gives back the gifts a character does not have.
--   * Every player, any time, on their own character. Free.
--   * Only what is missing: they are Rare (one each), so one the character already has anywhere (bags, Mog Safe,
--     wardrobes, worn) is skipped. One still waiting in the delivery box is NOT seen by the game's check, so the
--     reply says to take those out first; giving a second one there would be refused by the Rare rule anyway.
--   * Into the inventory only, one free slot each; with no room it says how many slots to free.
--   * A gift whose item is not on this server (its SQL file not loaded) is skipped with a line.
--   * Each gift's own "given once" marker is set too, so its log in gift does not send another one later.
--
--    (2026-11-29) The Forever weapons (Stringcutter 23030, Carbuncle's Crescent 23031) are squad-only: a free preview
--    for every squad; the player finds their own on Ventures (dev/armory/ventures.py).
-- 2. The squad has them from the start (the user: "by default can these be unlocked by all squad mates"). At every log
--    in, and after !betagifts, any of the four the character's squad collection lacks is added to it, the same
--    collection a trade to a mate fills (squad.lua xi.squad.onTrade: UnlockSquadItem). Every mate can then wear them;
--    nothing is taken from the player. Not for Iron, Steel and Silver characters: in those modes squad gear is only
--    what was traded (the user's hardcore rule), so a hardcore player trades a gift to a mate as before (it is
--    one-of-a-kind, so they keep theirs). Randomized squads get them. Bot players never.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('betagifts')

local GIFTS =
{
    { id = 25725, name = 'Forever Beta Shirt',  marker = '[FBShirt]Given' },
    { id = 23867, name = 'Forever Patch',       marker = '[FPatch]Given'  },
    { id = 23868, name = 'Forever Track Pants', marker = '[FJeans]Given'  },
    { id = 23869, name = 'Forever Gloves',      marker = '[FGloves]Given' },
    { id = 23875, name = 'Forever Whistle',     marker = '[FWhistle]Given', noSquad = true }, -- (2026-11-29) mounts, not squad gear
    -- (2026-11-29, the user: "a free preview: all beta players' squad mates will have these unlocked") the Forever
    -- weapons: in the squad collection only; the player's own come from Ventures, so !betagifts never hands them out
    { id = 23030, name = 'Stringcutter',         squadOnly = true },
    { id = 23031, name = "Carbuncle's Crescent", squadOnly = true },
    { id = 23032, name = 'Ferrywake',            squadOnly = true }, -- (2026-11-29 evening) the fishing polearm
    -- (2026-11-29 night, the user: "let's shelve the FOXI Polo shirt for now, I just tried it on and don't like it")
    -- the FOXI Polo (25723) is no longer added to squad collections; squads and players that have it keep it
}
local TOLD = '[FGifts]SquadTold' -- the one-time line about the squad having them
local TOLD_WEAPONS = '[FWeapons2]SquadTold' -- the one-time line about the Forever weapons (2: with Ferrywake)

-- (2026-11-30, the user: "make sure everyone gets it today; future people will just have to earn it in the Ventures tab")
-- modules/custom/sql/foxi_polo.sql marks every character a world has when the update arrives ([FPolo]Eligible), once
-- per world (server_variables [FPolo]Marked), so a character made later is never marked. A marked character gets one
-- FOXI Polo in the delivery box at its next log in; marker [FPolo]Given. Bot players never.
-- (2026-11-29 night, the user: "FOXI Polo, Stringcutter, Carbuncle's Crescent and Ferrywake should still be Ventures
-- only awards but I want the ForeverPole to be sent to all the players' boxes") Every character gets one ForeverPole
-- (23033) in the delivery box at its next log in (marker [FPole]Given), new ones too; !betagifts gives it back if it is
-- missing. The FOXI Polo log in gift is off ([FPolo]Eligible is no longer read); the polo is shelved (2026-11-29 night).
-- ok = a char var the character must have at 1 (nil: every character).
-- (2026-12-09, Hurami: "send everyone a Shell Scepter ... from Hurami") one Shell Scepter (17031, the level 1 club every
-- job can wear) in every character's delivery box at its next log in, sent by Hurami; new characters too.
local ONCE =
{
    { id = 23033, name = 'ForeverPole', given = '[FPole]Given', note = 'Use it for free fishing image support.' },
    { id = 17031, name = 'Shell Scepter', given = '[SScepter]Given', sender = 'Hurami' },
}

local function say(player, text)
    player:printToPlayer(text, xi.msg.channel.SYSTEM_3)
end

local function exists(id)
    return GetItemByID == nil or GetItemByID(id) ~= nil
end

local function isBot(player)
    if player:getCharVar('[Bot]Started') ~= 0 then
        return true
    end

    return BotIsBot ~= nil and BotIsBot(player:getID()) and true or false
end

-- sends each ONCE item this character is owed to the delivery box; returns the names sent
local function giveOnce(player)
    local sent = {}
    if isBot(player) or SendItemToDeliveryBox == nil then
        return sent
    end

    for _, gift in ipairs(ONCE) do
        if (gift.ok == nil or player:getCharVar(gift.ok) == 1) and player:getCharVar(gift.given) == 0 and exists(gift.id) then
            player:setCharVar(gift.given, 1)        -- marked first, so a send never repeats
            if not player:hasItem(gift.id) then
                local code = tonumber(SendItemToDeliveryBox(player:getName(), gift.id, 1, gift.sender or 'Forever Offline'))
                if code ~= nil and code >= 2 then   -- a clear failure: tried again at the next log in
                    player:setCharVar(gift.given, 0)
                    print(string.format('[betagifts] %s delivery for %s failed (code %d)', gift.name, player:getName(), code))
                else
                    table.insert(sent, gift)
                end
            end
        end
    end

    return sent
end

local function tellSent(player, sent)
    for _, gift in ipairs(sent) do
        if gift.sender then
            say(player, string.format('A gift from %s is in your delivery box: %s!', gift.sender, gift.name))
        else
            say(player, 'A gift from the XI: Forever Offline team is in your delivery box: ' .. gift.name .. '!' ..
                (gift.note and (' (' .. gift.note .. ')') or ''))
        end
    end
end

local function tradedGearOnly(player)
    local H = xi.hardcore
    if not (H and type(H.mode) == 'function') then
        return false
    end

    local mode = H.mode(player)
    return mode == H.IRON or mode == H.STEEL or mode == H.SILVER
end

-- adds the gifts the squad collection lacks; returns how many were added (nil when the squad functions are missing)
local function unlockForSquad(player)
    if UnlockSquadItem == nil or GetSquadUnlocks == nil or isBot(player) or tradedGearOnly(player) then
        return nil
    end

    local ok, unlocked = pcall(GetSquadUnlocks, player:getID())
    if not ok or type(unlocked) ~= 'table' then
        return nil
    end

    local added = 0
    for _, gift in ipairs(GIFTS) do
        if not gift.noSquad and not unlocked[gift.id] and exists(gift.id) then
            if pcall(UnlockSquadItem, player:getID(), gift.id) then
                added = added + 1
            end
        end
    end

    return added
end

m:addOverride('xi.player.onGameIn', function(player, firstLogin, zoning)
    local result = super(player, firstLogin, zoning)
    if zoning then
        return result
    end

    local ok, sent = pcall(giveOnce, player)
    if ok and type(sent) == 'table' then
        tellSent(player, sent)
    end

    local added = unlockForSquad(player)
    if added and added > 0 and player:getCharVar(TOLD) == 0 then
        player:setCharVar(TOLD, 1)
        say(player, 'Your squad can wear the Forever gifts too: every mate has them in the squad collection. (!betagifts gives you back any you are missing.)')
    end

    if added and added > 0 and player:getCharVar(TOLD_WEAPONS) == 0 and exists(23030) then
        player:setCharVar(TOLD_WEAPONS, 1)
        say(player, "A preview for your squad: Stringcutter, Carbuncle's Crescent and Ferrywake are in the squad collection. Your own may turn up on Ventures!")
    end

    return result
end)

local command = {}
command.cmdprops = { permission = 0, parameters = '' } -- every player, on their own character

command.onTrigger = function(player)
    unlockForSquad(player)

    -- the once-only items: anything still owed goes to the delivery box now; one already sent but no longer anywhere
    -- the game can see (bags, Mog Safe, wardrobes, worn) is given again below, into the inventory
    local okSent, sent = pcall(giveOnce, player)
    if okSent and type(sent) == 'table' then
        tellSent(player, sent)
    else
        sent = {}
    end

    local justSent = {}
    for _, gift in ipairs(sent) do
        justSent[gift.name] = true
    end

    local missing = {}
    local unknown = {}
    for _, gift in ipairs(GIFTS) do
        if not gift.squadOnly and not player:hasItem(gift.id) then
            if exists(gift.id) then
                table.insert(missing, gift)
            else
                table.insert(unknown, gift.name)
            end
        end
    end

    if not isBot(player) then
        for _, gift in ipairs(ONCE) do
            if (gift.ok == nil or player:getCharVar(gift.ok) == 1) and player:getCharVar(gift.given) == 1 and not justSent[gift.name]
                and exists(gift.id) and not player:hasItem(gift.id) then
                table.insert(missing, { id = gift.id, name = gift.name, marker = gift.given })
            end
        end
    end

    for _, name in ipairs(unknown) do
        say(player, string.format('%s is not on this server yet (it comes with an update).', name))
    end

    -- (2026-11-29) the Forever crab mount (mounts.lua), a key item: given back if it's missing
    local M = xi.xifoMounts
    if M and type(M.giveForeverCrab) == 'function' then
        local ok, given = pcall(M.giveForeverCrab, player, true)
        if ok and given then
            say(player, 'From the XI: Forever Offline team: the Forever Crab mount.')
        end
    end

    if #missing == 0 then
        if #sent == 0 then
            say(player, 'You already have every Forever gift. (One waiting in your delivery box counts once you take it out.)')
        end
        return
    end

    local free = player:getFreeSlotsCount()
    if free < #missing then
        say(player, string.format('You need %d free inventory slot%s for your Forever gifts; you have %d. Make room and try !betagifts again.',
            #missing, #missing == 1 and '' or 's', free))
        return
    end

    local given = {}
    for _, gift in ipairs(missing) do
        if player:addItem(gift.id) then
            player:setCharVar(gift.marker, 1)
            table.insert(given, gift.name)
        else
            say(player, string.format('%s could not be given (if one is waiting in your delivery box, take it out first).', gift.name))
        end
    end

    if #given > 0 then
        say(player, 'From the XI: Forever Offline team: ' .. table.concat(given, ', ') .. '.')
    end
end

xi.module.registerCommand('betagifts', command)

return m
