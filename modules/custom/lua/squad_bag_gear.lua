-----------------------------------
-- XI: Forever Offline: squad gear out of the mates' own bags (level 3; squad-bags-levels-plan-2026-12-03.md, step 2)
--
-- At level 3 of the launcher's choice (squad_bags.lua B.worldOn) nothing is free, gear included: a squad mate wears only
-- pieces that lie in ITS OWN bag (XITrove's warehouse_squad_item). The pieces stay in the bag while they are worn; two
-- equal rings need two in the bag. Unlocks ("given to the squad") and "Squad gets all gear" do not count at level 3.
--
-- Storage (2026-12-09, B2): the outfit is the mate's ordinary one, squad_equip, at every level (GetSquad's mate.equip,
-- written by SetSquadEquip). The places that decide WHAT may be worn ask G (squad.lua: equip, gearlist, auto-equip,
-- lockstyle, trade, give, call; squad_wsset.lua; xitrove.lua refuses to take a worn piece out of a bag, D20).
--   SQUAD_BSTART_<mate id> = 1 once the mate's starter gear was put into its bag (D21, once per mate)
-- Augments: a bag keeps them, but a worn piece gives its plain item's stats (an outfit holds an item number).
-- A library: registers nothing; squad.lua requires it.
--
-- (2026-12-09, owner's play test: starter pieces could not be taken out of a bag, "worn", after they were taken off)
-- Until B2 the level-3 outfit was meant to live apart, in the owner's char vars SQUAD_BEQ_<mate>_<job*100+slot> (D22),
-- through a wrapper of the map server's GetSquad / SetSquadEquip installed while squad.lua loaded. But the map server
-- loads the Lua modules before the C++ modules register those functions (map_engine.cpp: luautils::init, then
-- moduleutils::OnInit), so the wrapper was never in place: every outfit was read and written in squad_equip, and only
-- the starter gear (G.starter, which wrote the char vars itself) landed in SQUAD_BEQ_* - where the bag check read it,
-- frozen. The outfit now has one home, the one every world already used; the SQUAD_BEQ_* vars are no longer read.
-----------------------------------
local G = {}

local bags = require('modules/custom/lua/squad_bags')

G.START_VAR = 'SQUAD_BSTART_'
G.STARTER_MARK = 255

local SLOTS = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 255 }

local function hasBit(mask, n)
    return math.floor((tonumber(mask) or 0) / 2 ^ n) % 2 == 1
end

-- is this character's world at level 3 (bag gear)?
function G.on(owner)
    return bags.mode(owner)
end

-----------------------------------
-- the outfit: squad_equip, as at every level (B2)
-----------------------------------

-- every job's outfit of one mate: { [job] = { [slot] = itemId } } (the starter mark is slot 255), {} when unknown
function G.outfits(player, mateId)
    local getSquad = rawget(_G, 'GetSquad')
    if type(getSquad) ~= 'function' or player == nil then
        return {}
    end

    for _, mate in ipairs(getSquad(player:getID()) or {}) do
        if mate.id == mateId then
            return mate.equip or {}
        end
    end

    return {}
end

function G.set(player, mateId, job, slot, itemId)
    itemId = tonumber(itemId) or 0
    SetSquadEquip(mateId, job, slot, itemId > 0 and itemId or 0)
end

-- (B2) nothing is wrapped any more. A map process that did wrap GetSquad / SetSquadEquip (a reload of this file by the
-- engine's file watcher, after the C++ module had registered them) gets the map server's own functions back.
function G.install()
    local keep = rawget(_G, 'SQUAD_BAG_GEAR_RAW')
    if type(keep) == 'table' and type(keep.GetSquad) == 'function' and type(keep.SetSquadEquip) == 'function' then
        rawset(_G, 'GetSquad', keep.GetSquad)
        rawset(_G, 'SetSquadEquip', keep.SetSquadEquip)
        rawset(_G, 'SQUAD_BAG_GEAR_RAW', nil)
    end

    return true
end

-----------------------------------
-- what a mate has and wears
-----------------------------------

-- { [itemId] = quantity } in the mate's bag, or {} when it cannot be read
function G.stock(player, mateId)
    return bags.stock(player, mateId) or {}
end

function G.countIn(outfit, itemId, exceptSlot)
    local n = 0
    for slot, id in pairs(outfit or {}) do
        if id == itemId and slot ~= exceptSlot and slot ~= G.STARTER_MARK then
            n = n + 1
        end
    end

    return n
end

-- may this mate put itemId on in `slot` (job's outfit)? true, or false + a line for the player
function G.canWear(player, mate, job, itemId, slot, name)
    local have = G.stock(player, mate.id)[itemId] or 0
    local used = G.countIn((mate.equip or {})[job], itemId, slot)
    if have > used then
        return true
    end

    if have == 0 then
        return false, string.format('%s is not in %s\'s bag. Put it in with the Bag window, or trade it to %s.', name or 'That item', mate.name, mate.name)
    end

    return false, string.format('%s has only %d %s in its bag, and wears %s already.', mate.name, have, name or 'of that item',
        used == 1 and 'it' or 'all of them')
end

-- may this piece be shown as a look (lockstyle)? Only one in the bag is needed (D19)
function G.canShow(player, mate, itemId, name)
    if (G.stock(player, mate.id)[itemId] or 0) > 0 then
        return true
    end

    return false, string.format('%s is not in %s\'s bag: at this level a look must be in the bag too.', name or 'That item', mate.name)
end

-- the bag pieces that fit a slot for this job and level: { { id, level, name } }, best (highest level) first
function G.listFor(player, mate, job, slot, level)
    local _, order = bags.stock(player, mate.id)
    local found = {}
    for _, itemId in ipairs(order or {}) do
        local ok, info = pcall(GetSquadItemInfo, itemId)
        if ok and type(info) == 'table' and info.valid and hasBit(info.slot, slot) and (info.level or 0) <= level
            and hasBit(info.jobs, job - 1) then
            found[#found + 1] = { id = itemId, level = info.level or 0, name = info.name or tostring(itemId) }
        end
    end

    table.sort(found, function(x, y)
        return x.level > y.level or (x.level == y.level and x.name < y.name)
    end)

    return found
end

-- { [itemId] = true } of the mate's bag (auto-equip's candidates at level 3)
function G.candidates(player, mateId)
    local out = {}
    for itemId, qty in pairs(G.stock(player, mateId)) do
        if qty > 0 then
            out[itemId] = true
        end
    end

    return out
end

-- At a call: the outfit with only what the bag holds (weapons first, then slot order), and the looks with only pieces
-- in the bag. Returns outfit, looks, { dropped item ids }. The saved outfit is not changed: a piece put back into the
-- bag is worn again at the next call.
function G.fit(player, mate, outfit, looks)
    local have = G.stock(player, mate.id)
    local left = {}
    for id, qty in pairs(have) do
        left[id] = qty
    end

    local kept, dropped = {}, {}
    for _, slot in ipairs(SLOTS) do
        local id = outfit and outfit[slot]
        if id ~= nil then
            if slot == G.STARTER_MARK then
                kept[slot] = id
            elseif (left[id] or 0) > 0 then
                left[id] = left[id] - 1
                kept[slot] = id
            elseif id ~= 0 then
                dropped[#dropped + 1] = id
            end
        end
    end

    local shown = nil
    if type(looks) == 'table' then
        shown = {}
        for slot, id in pairs(looks) do
            if (have[id] or 0) > 0 then
                shown[slot] = id
            end
        end
    end

    return kept, shown, dropped
end

-- how many of itemId this mate wears now (its main job's outfit); a look counts as one when nothing else does.
-- xitrove.lua refuses to take pieces out of the bag below this number (D20). `mate` is GetSquad's (its equip is read).
function G.wornCount(player, mate, itemId, looks)
    local n = G.countIn((mate.equip or {})[mate.mjob], itemId, nil)
    if n == 0 and type(looks) == 'table' then
        for _, id in pairs(looks) do
            if id == itemId then
                return 1
            end
        end
    end

    return n
end

-----------------------------------
-- starter gear (D21): once per mate, as real items in its bag
-----------------------------------
-- gear = { [slot] = itemId } (squad.lua starterGearFor). Returns how many pieces went in.
-- (B2) Worn through the mate's ordinary outfit (squad_equip), and only in a slot that is empty there: a piece it already
-- wears stays. No starter mark in squad_equip: that mark is levels 1 and 2's (their free starter gear); SQUAD_BSTART_
-- is level 3's "once per mate".
function G.starter(player, mate, gear)
    if player:getCharVar(G.START_VAR .. mate.id) == 1 or not bags.ready() then
        return 0
    end

    local worn = type(mate.equip) == 'table' and mate.equip[mate.mjob] or {}
    local n = 0
    for slot, itemId in pairs(gear or {}) do
        local ok = bags.add(player, mate.id, itemId, 1, 'starter')
        if ok then
            if worn[slot] == nil then
                G.set(player, mate.id, mate.mjob, slot, itemId)
            end

            n = n + 1
        end
    end

    player:setCharVar(G.START_VAR .. mate.id, 1)
    return n
end

-----------------------------------
-- a piece of gear traded to a mate at level 3 (D18): into its bag. A piece with augments or a signature is handed back
-- (a trade would lose them); the Bag window keeps them. Always true (handled).
-----------------------------------
local function special(player, slot)
    local found = false
    pcall(function()
        for _, item in ipairs(player:getItems(xi.inv.INVENTORY) or {}) do
            if item:getSlotID() == slot then
                local sig = item:getSignature()
                if type(sig) == 'string' and sig ~= '' then
                    found = true
                end

                for _, b in pairs(item:getExData() or {}) do
                    if (tonumber(b) or 0) ~= 0 then
                        found = true
                    end
                end
            end
        end
    end)

    return found
end

function G.onTrade(player, owner, trust, offer, name, say)
    if special(player, offer.slot) then
        player:printToPlayer(string.format('%s has augments or a signature, which a trade would lose. Put it into %s\'s bag with the Bag window (Squads menu -> Bag).',
            name, trust:getPacketName()), xi.msg.channel.SYSTEM_3)
        return true
    end

    -- (step 3) the whole stack goes in: arrows, bolts, bullets and throwing items are counted per shot
    local handled = bags.onTrade(player, owner, trust, { itemId = offer.itemId, slot = offer.slot, quantity = offer.quantity }, name, say)
    G.refillAmmo(owner, trust, offer.itemId)
    -- (step 4) jugs and pet food are equipment (ammo slot): counted at once too
    local okItems, items = pcall(require, 'modules/custom/lua/squad_bag_items')
    if okItems and type(items) == 'table' then
        pcall(items.refill, owner, trust, offer.itemId)
    end

    return handled
end

-- After ammunition went into the bag of a mate who is out: if it is the ammo it was called with, it may fire them now
-- (the Bag window's puts are seen at the next call).
function G.refillAmmo(owner, trust, itemId)
    if trust:getLocalVar('SQUAD_AMMO_BAG') ~= 1 then
        return
    end

    local mateId = trust:getLocalVar('SQUAD_ID') -- (mates only: a mate's ammo bag)
    local worn = (G.outfits(owner, mateId)[trust:getMainJob()] or {})[3]
    if worn ~= itemId then
        return
    end

    trust:setLocalVar('SQUAD_AMMO_LEFT', G.stock(owner, mateId)[itemId] or 0)
    trust:setLocalVar('SQUAD_AMMO_TOLD', 0)
end

-----------------------------------
-- ammunition per shot (step 3, squad-bags-levels-step3-design-2026-12-03.md)
--
-- At a call the mate is told how many of its ammo lie in its bag (trust local vars, names as in squad_gear_rules.h):
--   SQUAD_AMMO_BAG  = 1  -> the map server counts every shot it fires (Double/Triple Shot, Barrage, Recycle as a player's)
--   SQUAD_AMMO_LEFT = n  -> how many it may still fire; at 0 it stops shooting (trust_controller hasRangedWeapon)
-- The map server lowers SQUAD_AMMO_LEFT itself and calls xi.squad.onAmmoUsed, which takes the shots out of the bag.
-----------------------------------
G.AMMO_COUNTED = 'SQUAD_AMMO_BAG'
G.AMMO_LEFT    = 'SQUAD_AMMO_LEFT'
G.AMMO_TOLD    = 'SQUAD_AMMO_TOLD'
G.AMMO_SLOT    = 3

-- outfit = the outfit the mate was spawned with ({ [slot] = itemId }). Returns how many it may fire (0 = none / not
-- level 3). Below level 3 nothing is set: ammunition is not used up, as before.
function G.armAmmo(player, trust, mate, outfit)
    if not G.on(player) then
        return 0
    end

    -- (no ammunition worn - a throwing weapon, or none: nothing to count, and the weapon skill scripts must not cut hits)
    local ammoId = tonumber(type(outfit) == 'table' and outfit[G.AMMO_SLOT] or 0) or 0
    if ammoId <= 0 then
        trust:setLocalVar(G.AMMO_COUNTED, 0)
        return 0
    end

    local left = G.stock(player, mate.id)[ammoId] or 0
    trust:setLocalVar(G.AMMO_COUNTED, 1)
    trust:setLocalVar(G.AMMO_LEFT, left)
    trust:setLocalVar(G.AMMO_TOLD, 0)
    return left
end

-- Called by the map server (battleutils::SquadSpendAmmo) after `spent` shots of ammoId; `left` is what the map server
-- now counts. Each shot is taken out of the bag; if the bag cannot give one (taken out meanwhile, XITrove halted),
-- the counter goes to 0 and the mate stops. At 0 the owner is told once per call.
-- deps (tests only) = { use = function(owner, mateId, itemId), name = function(itemId) }
function G.onAmmoUsed(trust, ammoId, spent, left, deps)
    deps = deps or {}
    local owner = trust:getMaster()
    local mateId = trust:getLocalVar('SQUAD_ID') -- (mates only: a mate's ammo bag)
    if owner == nil or mateId == 0 then
        return
    end

    local use = deps.use or bags.use
    local bagLeft = nil
    for _ = 1, math.max(0, tonumber(spent) or 0) do
        local ok, rest = use(owner, mateId, ammoId)
        if not ok then
            print(string.format('[squad_bag_gear] mate %d: ammunition %d could not be taken from the bag (%s); it stops shooting',
                mateId, tonumber(ammoId) or 0, tostring(rest)))
            bagLeft = 0
            break
        end

        bagLeft = tonumber(rest) or 0
    end

    -- the bag is the truth: if it holds fewer than the map server counts, follow the bag
    local now = tonumber(left) or 0
    if bagLeft ~= nil and bagLeft < now then
        now = bagLeft
        trust:setLocalVar(G.AMMO_LEFT, now)
    end

    if now <= 0 and trust:getLocalVar(G.AMMO_TOLD) == 0 then
        trust:setLocalVar(G.AMMO_TOLD, 1)
        local name = deps.name and deps.name(ammoId) or nil
        if name == nil then
            local okI, info = pcall(GetSquadItemInfo, ammoId)
            name = okI and type(info) == 'table' and info.name or 'ammunition'
        end

        owner:printToPlayer(string.format('%s is out of %s. Trade it more, or put more into its bag and call it again.',
            trust:getPacketName(), name), (xi and xi.msg and xi.msg.channel and xi.msg.channel.SYSTEM_3) or 0)
    end
end

return G
