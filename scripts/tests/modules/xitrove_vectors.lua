-----------------------------------
-- XITrove M3: the restore fence of the C++ module against the SHARED test vectors of the launcher
-- (kit repository, dev/trove-tests/fence_vectors.txt). The launcher's guard and preflight are tested against the same
-- file (dev/trove-tests/test_trove_guard.py), so the launcher and the server cannot drift apart unnoticed.
--
-- The file's path comes from the environment variable XITROVE_VECTORS (the test runner sets it); without it the test
-- reports that it had nothing to run. Disposable test database only (XiTroveTest exists only in the xi_test binary).
-----------------------------------

local function XiTrovePut(p, ...)
    return rawget(_G, 'XiTrovePut')(p, XiTroveScope(p), ...)
end

local WIND_CRYSTAL = 4098

local function trim(s)
    return (string.gsub(s, '^%s*(.-)%s*$', '%1'))
end

local function vectors()
    local path = os.getenv('XITROVE_VECTORS')
    if path == nil or path == '' then
        return nil
    end

    local file = assert(io.open(path, 'r'), 'the vectors file cannot be opened: ' .. path)
    local out = {}
    for line in file:lines() do
        if trim(line) ~= '' and string.sub(line, 1, 1) ~= '#' then
            local parts = {}
            for part in string.gmatch(line, '[^|]+') do
                parts[#parts + 1] = trim(part)
            end

            assert(#parts == 5, 'a vector line with ' .. #parts .. ' parts: ' .. line)
            out[#out + 1] =
            {
                name     = parts[1],
                record   = parts[2] ~= '-' and tonumber(parts[2]) or nil,
                created  = parts[3],
                var      = parts[4] ~= '-' and tonumber(parts[4]) or nil,
                expected = parts[5],
            }
        end
    end

    file:close()
    return out
end

describe('Module: xitrove fence vectors (M3, shared with the launcher)', function()
    local players = {}

    before_each(function()
        XiTroveTest.reset()
        XiTroveTest.setEnabled(true)
        XiTroveTest.coopGuestTable(false)
        players = {}
    end)

    after_each(function()
        for _, p in ipairs(players) do
            XiTroveTest.cleanAccount(XiTroveTest.accid(p))
        end

        XiTroveTest.reset()
    end)

    it('the C++ fence gives what every shared vector expects', function()
        local list = vectors()
        assert(list ~= nil, 'XITROVE_VECTORS is not set: the shared vectors were not run')
        assert(#list >= 10, 'only ' .. #list .. ' vectors were read')
        for _, v in ipairs(list) do
            local p = xi.test.world:spawnPlayer({ zone = xi.zone.GM_HOME })
            players[#players + 1] = p
            local charid, accid = p:getID(), XiTroveTest.accid(p)
            assert(XiTroveInfo(p).ok, v.name .. ': fixture: info')
            if v.record ~= nil then
                -- a real transfer makes the record; then it is set to the vector's values
                p:addItem(WIND_CRYSTAL, 2)
                local slot = p:findItem(WIND_CRYSTAL):getSlotID()
                local view = XiTroveInvSlot(p, slot)
                assert(XiTrovePut(p, 'vec' .. charid, slot, view.itemId, 1, view.fp).ok, v.name .. ': fixture: a transfer')
                XiTroveTest.setFenceGen(accid, charid, v.record)
                if v.created == 'other' then
                    XiTroveTest.setFenceCreated(accid, charid, '2001-01-01 00:00:00')
                end
            end

            XiTroveTest.setCharVarDb(charid, '[WH]gen', v.var)
            local locked = XiTroveInfo(p).locked
            local expected = (v.expected == 'ok') and '' or v.expected
            assert(locked == expected, string.format('%s: the fence says "%s", the vector expects "%s"', v.name, tostring(locked), v.expected))
        end
    end)

    -- (2026-12-09, Discord: "Your trove is closed" after a character was deleted in the launcher) The launcher's delete
    -- keeps the chars row with accid 0 and removes its char vars, '[WH]gen' with them; the record stays. Such a
    -- character can never log in, so the account's fence leaves it out (launcher_trove.fence_issues does the same).
    -- The deleted character here is the test player itself: its database row is changed, the entity keeps its account.
    it('a character deleted in the launcher (accid 0, no token) does not lock the account', function()
        local p = xi.test.world:spawnPlayer({ zone = xi.zone.GM_HOME })
        players[#players + 1] = p
        local charid, accid = p:getID(), XiTroveTest.accid(p)
        assert(XiTroveInfo(p).ok, 'fixture: info')
        p:addItem(WIND_CRYSTAL, 2)
        local slot = p:findItem(WIND_CRYSTAL):getSlotID()
        local view = XiTroveInvSlot(p, slot)
        assert(XiTrovePut(p, 'del' .. charid, slot, view.itemId, 1, view.fp).ok, 'fixture: a transfer')
        assert(#XiTroveTest.fenceRows(accid) == 1, 'fixture: one record')

        XiTroveTest.moveCharToAccount(charid, 0)
        XiTroveTest.setCharVarDb(charid, '[WH]gen', nil)
        local locked = XiTroveInfo(p).locked
        local row = XiTroveTest.accountRow(accid)[1]
        XiTroveTest.moveCharToAccount(charid, accid) -- (back, so the account's clean-up finds it)
        assert(locked == '', 'a deleted character locked the trove: "' .. tostring(locked) .. '"')
        assert(row.lock_state == '', 'the lock was saved: "' .. tostring(row.lock_state) .. '"')

        -- the same character, living (its account back) and without its token, is still caught
        local again = XiTroveInfo(p).locked
        assert(again == 'restored', 'a living character without its token was not caught: "' .. tostring(again) .. '"')
    end)
end)
