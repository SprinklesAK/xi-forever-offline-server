-- Squad: a mate that keeps a distance holds its place after being attacked (2026-12-10, Discord Jaymz "squad run away
-- through walls": "mate is set to not be in melee and they draw agro they run away from the mob"; report
-- C:\xifo-dev\reports\squad-ranged-mate-runs-with-aggro-2026-12-10.md).
-- The rule is C++ (squad_position.h HoldsAfterHate, with its own static_asserts; trust_controller.cpp PathOutToDistance):
-- checked here in the sources, and the same rule worked through in Lua.
--   luajit test_squad_hold_after_hate.lua <server folder>
local SERVER = assert(arg[1], 'usage: test_squad_hold_after_hate.lua <server folder>')
local passed, failed = 0, 0
local function check(c, label) if c then passed = passed + 1 else failed = failed + 1 io.write('FAIL: ', label, '\n') end end
local function readAll(p) local f = assert(io.open(p, 'rb')); local s = f:read('*a'); f:close(); return (s:gsub('\r\n', '\n')) end
local function has(text, needle) return text:find(needle, 1, true) ~= nil end

local posH   = readAll(SERVER .. '/src/map/ai/helpers/squad_position.h')
local trustC = readAll(SERVER .. '/src/map/ai/controllers/trust_controller.cpp')
local trustH = readAll(SERVER .. '/src/map/ai/controllers/trust_controller.h')

-- the helper and its constant
check(has(posH, 'inline constexpr int64_t HoldAfterHateMs = 6000;'), 'six seconds')
check(has(posH, 'return wasAttacked && sinceMs >= 0 && sinceMs < HoldAfterHateMs && distance <= amount + tolerance;'), 'the rule itself')
check(select(2, posH:gsub('static_assert%(!?HoldsAfterHate', '')) == 6, 'six compile-time checks of the rule')

-- the controller: the time is taken while a monster is on the mate, and read before any new spot is picked
check(has(trustH, 'timer::time_point m_LastAttackedTime{};'), 'the controller remembers when it was last attacked')
local from = assert(trustC:find('void CTrustController::PathOutToDistance', 1, true))
local body = trustC:sub(from)
local stamp = body:find('m_LastAttackedTime = m_Tick;', 1, true)
local hold  = body:find('squad::position::HoldsAfterHate(m_LastAttackedTime != timer::time_point{},', 1, true)
local pick  = body:find('const bool tooClose = currentDistanceToTarget < amount - tolerance;', 1, true)
check(stamp ~= nil and hold ~= nil and pick ~= nil and stamp < hold and hold < pick,
    'PathOutToDistance: stamped in the attacked branch, held before the "too close" reposition')
check(has(body:sub(hold - 60, hold), 'POwner->GetLocalVar("SQUAD_ID") != 0 &&'), 'squad mates only: ordinary trusts are unchanged')

-- the same rule in Lua: what a player sees
local function holds(wasAttacked, sinceMs, distance, amount, tolerance)
    return wasAttacked and sinceMs >= 0 and sinceMs < 6000 and distance <= amount + tolerance
end

-- a White Mage at Range far (20): the monster came to it (3 yalms) and the tank takes it back
check(holds(true, 1000, 3, 20, 4), 'one second after the Provoke: it stays (it ran straight back before)')
check(holds(true, 5900, 3, 20, 4), 'hate flips back within six seconds: it never moved')
check(not holds(true, 6000, 3, 20, 4), 'six quiet seconds: it goes back out to its distance, as before')
check(not holds(false, 0, 3, 20, 4), 'a mate that was never attacked: as before (1 s when the tank brought the monster to it)')
check(not holds(true, 1000, 30, 20, 4), 'the monster was pulled away beyond its distance: it walks in to reach it')

io.write(string.format('\ntest_squad_hold_after_hate: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
