-----------------------------------
-- XI: Forever Offline: what a squad mate uses up from its own bag at level 3, besides food, medicines, juices and
-- ammunition (squad-bags-levels-plan-2026-12-03.md, step 4, D9): BST jug pets and pet food, NIN ninja tools, COR Quick
-- Draw cards. (Throwing items in the ammo slot are counted per shot with the ammunition, step 3.)
--
-- At a call (level 3) the mate gets a copy of its bag's counts on itself (trust local vars, no database read per check):
--   SQUAD_BAG_ON      = 1
--   SQUAD_BAG_<item>  = how many of that item its bag holds
-- What uses one up lowers the copy and takes it out of the bag (squad_bags.lua B.use). If the bag holds fewer (the owner
-- took some out with the Bag window), the bag wins and the copy drops. A stack traded to the mate is counted at once;
-- what the Bag window puts in is counted at the next call.
-- The map server reads the same vars for ninja tools (battleutils::HasNinjaTool) and calls xi.squad.onBagItemUsed.
-- Below level 3 SQUAD_BAG_ON is 0 and everything stays as before (free).
-- A library: registers nothing; squad.lua requires it.
-----------------------------------
local I = {}

local bags = require('modules/custom/lua/squad_bags')

I.ON_VAR  = 'SQUAD_BAG_ON'
I.PREFIX  = 'SQUAD_BAG_'
I.TOLD    = 'SQUAD_BAG_TOLD_'

-- the kinds this file counts, with names for the "out of" lines (ninja tools and cards are no equipment, so the
-- squad item info has no name for them)
I.NINJA_TOOLS =
{
    [1161] = 'Uchitake', [1164] = 'Tsurara', [1167] = 'Kawahori-ogi', [1170] = 'Makibishi', [1173] = 'Hiraishin',
    [1176] = 'Mizu-deppo', [1179] = 'Shihei', [1182] = 'Jusatsu', [1185] = 'Kaginawa', [1188] = 'Sairui-ran',
    [1191] = 'Kodoku', [1194] = 'Shinobi-tabi', [2553] = 'Sanjaku-tenugui', [2555] = 'Soshi', [2642] = 'Kabenro',
    [2643] = 'Jinko', [2644] = 'Ryuno', [2970] = 'Mokujin', [2971] = 'Inoshishinofuda', [2972] = 'Shikanofuda',
    [2973] = 'Chonofuda', [8803] = 'Ranka', [8804] = 'Furusumi',
}

I.CARDS =
{
    [2176] = 'Fire Card', [2177] = 'Ice Card', [2178] = 'Wind Card', [2179] = 'Earth Card', [2180] = 'Thunder Card',
    [2181] = 'Water Card', [2182] = 'Light Card', [2183] = 'Dark Card', [2974] = 'Trump Card',
}
I.TRUMP_CARD = 2974

-- pet food biscuits, weakest first
I.BISCUITS = { 17016, 17017, 17018, 17019, 17020, 17021, 17022, 17023 }

-- the lowest jug pet id (as beastmaster.lua getValidJugPetID: ammo with a smaller subskill is no jug)
I.FIRST_JUG_PET = 21 -- xi.petId.SHEEP_FAMILIAR

local armed = {} -- trust entity id -> { item ids copied at the call }

local function channel()
    return (xi and xi.msg and xi.msg.channel and xi.msg.channel.SYSTEM_3) or 0
end

local function itemName(itemId)
    local name = I.NINJA_TOOLS[itemId] or I.CARDS[itemId]
    if name then
        return name
    end

    local ok, info = pcall(GetSquadItemInfo, itemId)
    return ok and type(info) == 'table' and info.name or ('item ' .. tostring(itemId))
end

I.itemName = itemName

-- is this one of the kinds counted here that the trade would otherwise refuse (no equipment)?
function I.isTool(itemId)
    return I.NINJA_TOOLS[itemId] ~= nil or I.CARDS[itemId] ~= nil
end

function I.on(trust)
    return trust ~= nil and trust:getLocalVar(I.ON_VAR) == 1
end

function I.count(trust, itemId)
    return trust:getLocalVar(I.PREFIX .. itemId)
end

-- At a call: copy the bag's counts onto the mate (level 3), or switch counting off (levels 1-2). Returns the number
-- of different items copied.
function I.arm(player, trust, mateId)
    local id = trust:getID()
    armed[id] = nil
    if not bags.mode(player) then
        trust:setLocalVar(I.ON_VAR, 0)
        return 0
    end

    local have, order = bags.stock(player, mateId)
    local list = {}
    for _, itemId in ipairs(order or {}) do
        local n = have[itemId] or 0
        if n > 0 then
            trust:setLocalVar(I.PREFIX .. itemId, n)
            list[#list + 1] = itemId
        end
    end

    armed[id] = list
    trust:setLocalVar(I.ON_VAR, 1)

    -- a Ninja (main or support job) without any tool, a Corsair without any card: said once at the call
    local NIN, COR = 13, 17
    local function anyOf(kind)
        for _, itemId in ipairs(list) do
            if kind[itemId] then
                return true
            end
        end

        return false
    end

    if (trust:getMainJob() == NIN or trust:getSubJob() == NIN) and not anyOf(I.NINJA_TOOLS) then
        I.tellOnce(trust, 'tools', string.format('%s has no ninja tools in its bag, so it casts no ninjutsu. Trade it tools.', trust:getPacketName()))
    end

    if trust:getMainJob() == COR and not anyOf(I.CARDS) then
        I.tellOnce(trust, 'cards', string.format('%s has no cards in its bag, so it uses no Quick Draw. Trade it cards.', trust:getPacketName()))
    end

    return #list
end

-- the item ids copied at the call that the mate still has
function I.items(trust)
    local out = {}
    for _, itemId in ipairs(armed[trust:getID()] or {}) do
        if I.count(trust, itemId) > 0 then
            out[#out + 1] = itemId
        end
    end

    return out
end

-- Once per call and key: a line for the owner.
function I.tellOnce(trust, key, text)
    local owner = trust:getMaster()
    if owner == nil or trust:getLocalVar(I.TOLD .. key) == 1 then
        return
    end

    trust:setLocalVar(I.TOLD .. key, 1)
    owner:printToPlayer(text, channel())
end

-- The copy was lowered by `n` (by the map server, or by take below): take them out of the bag. If the bag cannot give
-- them, the copy goes to 0 (the bag wins). deps (tests only) = { use = function(owner, mateId, itemId) }
function I.spent(trust, itemId, n, deps)
    local owner  = trust:getMaster()
    local mateId = trust:getLocalVar('SQUAD_ID') -- (mates only: a mate's bag items)
    if owner == nil or mateId == 0 then
        return
    end

    local use = (deps and deps.use) or bags.use
    local bagLeft = nil
    for _ = 1, math.max(0, tonumber(n) or 0) do
        local ok, rest = use(owner, mateId, itemId)
        if not ok then
            print(string.format('[squad_bag_items] mate %d: item %d could not be taken from the bag (%s)', mateId, itemId, tostring(rest)))
            bagLeft = 0
            break
        end

        bagLeft = tonumber(rest) or 0
    end

    if bagLeft ~= nil and bagLeft < I.count(trust, itemId) then
        trust:setLocalVar(I.PREFIX .. itemId, bagLeft)
    end

    if I.count(trust, itemId) <= 0 then
        I.tellOnce(trust, 'out' .. itemId, string.format('%s is out of %s. Trade it more, or put more into its bag and call it again.',
            trust:getPacketName(), itemName(itemId)))
    end
end

-- Uses n of an item: true when the mate had them (they are gone now), false when not (nothing happens).
function I.take(trust, itemId, n, deps)
    n = n or 1
    local have = I.count(trust, itemId)
    if have < n then
        return false
    end

    trust:setLocalVar(I.PREFIX .. itemId, have - n)
    I.spent(trust, itemId, n, deps)
    return true
end

-- After a trade to a mate who is out: its copy of that item follows the bag.
function I.refill(owner, trust, itemId)
    if not I.on(trust) then
        return
    end

    local mateId = trust:getLocalVar('SQUAD_ID') -- (mates only: a mate's bag items)
    local have = bags.stock(owner, mateId) or {}
    local n = have[itemId] or 0
    trust:setLocalVar(I.PREFIX .. itemId, n)
    trust:setLocalVar(I.TOLD .. 'out' .. itemId, 0)
    if n > 0 then
        local list = armed[trust:getID()] or {}
        local known = false
        for _, id in ipairs(list) do
            known = known or id == itemId
        end

        if not known then
            list[#list + 1] = itemId
            armed[trust:getID()] = list
        end
    end
end

-----------------------------------
-- Beastmaster
-----------------------------------
-- The best jug in the bag the mate's level allows: itemId, pet id - or nil. info(itemId) = GetSquadItemInfo (tests: a fake)
-- (owner, 2026-12-07: a named jug pet) the jug in its bag that calls this pet id: item id, pet id; nil without one
function I.jugForPet(trust, petId, info)
    info = info or GetSquadItemInfo
    for _, itemId in ipairs(I.items(trust)) do
        local ok, it = pcall(info, itemId)
        if ok and type(it) == 'table' and it.valid and (it.skill or 0) == 0 and (it.subskill or 0) == petId then
            return itemId, petId
        end
    end

    return nil, nil
end

function I.jugFor(trust, level, info)
    info = info or GetSquadItemInfo
    local best, bestPet, bestLevel = nil, nil, -1
    for _, itemId in ipairs(I.items(trust)) do
        local ok, it = pcall(info, itemId)
        if ok and type(it) == 'table' and it.valid and (it.skill or 0) == 0 and (it.subskill or 0) >= I.FIRST_JUG_PET
            and (it.level or 0) <= level and (it.level or 0) > bestLevel then
            best, bestPet, bestLevel = itemId, it.subskill, it.level or 0
        end
    end

    return best, bestPet
end

-- The best pet food biscuit in the bag the mate's level allows, or nil.
function I.biscuitFor(trust, level, info)
    info = info or GetSquadItemInfo
    local best = nil
    for _, itemId in ipairs(I.BISCUITS) do
        if I.count(trust, itemId) > 0 then
            local ok, it = pcall(info, itemId)
            if ok and type(it) == 'table' and (it.level or 0) <= level then
                best = itemId
            end
        end
    end

    return best
end

-----------------------------------
-- Corsair: a Quick Draw card (its element's, else a Trump Card)
-----------------------------------
function I.cardFor(trust, cardId)
    if I.count(trust, cardId) > 0 then
        return cardId
    end

    if I.count(trust, I.TRUMP_CARD) > 0 then
        return I.TRUMP_CARD
    end

    return nil
end

return I
