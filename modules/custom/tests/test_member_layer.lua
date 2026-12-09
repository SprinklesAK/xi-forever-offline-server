-- (2026-12-09, unified gambits: the member layer) squad and Gambits features find their members through
-- squad_members.lua (mates, the party's bots and you), not by looking for trusts themselves. This test counts the
-- trust-only lookups in every squad*.lua and gambits*.lua file and fails when a file has more than it had when the member
-- layer came in. A feature that is really for squad mates only (calling, gear, bags, ciphers, mounts ...) marks the line
-- with the comment "(mates only)", which is not counted. Lower the number here when a file is moved onto the member layer.
--   luajit test_member_layer.lua <server root>
local server = assert(arg[1], 'usage: test_member_layer.lua <server root>')
local passed, failed = 0, 0
local function check(c, l)
    if c then
        passed = passed + 1
    else
        failed = failed + 1
        io.write('FAIL: ', l, '\n')
    end
end

-- the trust-only ways of finding a member
local PATTERNS =
{
    'getObjType%(%)%s*==%s*xi%.objType%.TRUST', 'getObjType%(%)%s*~=%s*xi%.objType%.TRUST', "getLocalVar%('SQUAD_ID'%)",
    'squadTrusts%(', 'GetSquad%(', 'summonedMate%(', 'mateOut%(', 'findMate%(', ':isTrust%(%)',
}

-- the most each file may have (2026-12-09, after the editor, roles and !idle moved to the member layer); squad_members.lua is the layer itself and not counted
local BASELINE =
{
    ['gambits_squad.lua'] = 12, ['squad.lua'] = 131, ['squad_actions.lua'] = 5, ['squad_bag_gear.lua'] = 3,
    ['squad_bag_items.lua'] = 2, ['squad_bags.lua'] = 2, ['squad_bard_walk.lua'] = 6, ['squad_chain.lua'] = 1,
    ['squad_ciphers.lua'] = 2, ['squad_item_rule.lua'] = 1, ['squad_jobs.lua'] = 2, ['squad_juice.lua'] = 4,
    ['squad_logic.lua'] = 2, ['squad_meals.lua'] = 5, ['squad_meds.lua'] = 2, ['squad_mount.lua'] = 4,
    ['squad_pack.lua'] = 2, ['squad_puppet.lua'] = 11, ['squad_rulesets.lua'] = 2, ['squad_shell.lua'] = 1,
    ['squad_space.lua'] = 1, ['squad_summoner.lua'] = 19, ['squad_ventures.lua'] = 2,
}

local dir = string.format('%s/modules/custom/lua', server)
local listing = io.popen(string.format('dir /b "%s\\squad*.lua" "%s\\gambits*.lua" 2>nul', dir:gsub('/', '\\'), dir:gsub('/', '\\')))
if listing == nil or listing:read(0) == nil then
    listing = io.popen(string.format('ls "%s" 2>/dev/null', dir))
end

local files = {}
for name in (listing and listing:lines() or function() end) do
    name = name:match('([^/\\]+)$')
    if name and (name:match('^squad.*%.lua$') or name:match('^gambits.*%.lua$')) and name ~= 'squad_members.lua' then
        files[#files + 1] = name
    end
end

check(#files > 10, string.format('found the squad and Gambits files (%d)', #files))
for _, name in ipairs(files) do
    local f = io.open(string.format('%s/%s', dir, name), 'r')
    local count = 0
    for line in f:lines() do
        if not line:find('(mates only)', 1, true) then
            local code = line:match('^(.-)%-%-') or line
            for _, pattern in ipairs(PATTERNS) do
                for _ in code:gmatch(pattern) do
                    count = count + 1
                end
            end
        end
    end

    f:close()
    local most = BASELINE[name] or 0
    check(count <= most, string.format('%s: %d trust-only lookups, at most %d (use squad_members.lua, or mark "(mates only)")',
        name, count, most))
end

io.write(string.format('test_member_layer: %d passed, %d failed\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
