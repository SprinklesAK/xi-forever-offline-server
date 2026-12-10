-----------------------------------
-- !help (XI: Forever Offline, 2026-11-29; Quaiton: "get !help command system message on login ... show an ingame
-- window with all currently available common and gm commands ... maybe highlight new commands")
--
--   !help                 the topics, and one line on how to read them
--   !help <topic>         squad, gear, fight, camp, chat, bots, me, addons, gm (GM characters), new
--   !help hint off | on   the reminder line at log in
--
-- At log in (not when zoning) one line says that !help exists, until "!help hint off". The texts follow the
-- #in-game-commands post and https://xiforever.com/guides/commands.html: keep them in step when a command changes.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('xifo_help')

local CH = xi.msg.channel.SYSTEM_3
local HINT_OFF = '[Help]HintOff'
local GUIDE = 'xiforever.com/guides/commands.html'
local NEW_IN = 'v0.4.0'

local TOPICS =
{
    { 'squad', 'your mates', {
        '!squad  list your mates  |  !squad call [slot | all]  |  !squad dismiss [slot]',
        '!squad new <name> <job> [level]  a new mate, e.g. !squad new Bob WAR 10',
        '!squad job <slot> <job>  |  !squad sub <slot> <job | none>  |  !squad levels <slot>',
        '!squad look <slot> <race> <face 1-16>  |  !squad size <slot> small | medium | large  (once each)',
        '!squad rename <slot> <name>  |  !squad delete <slot>  |  !squad food  |  !squad lore <slot>',
        '!squad sync <name> | off  Level Sync your party  |  !squad chat on | off | test',
        '!squad order 3,1,2  |  !squad town on | off  |  !squad random  (Randomized: each mate\'s jobs)',
        '!squad avatar [mate] [avatar | auto]  |  !date  the romance menu',
        'Changes apply when you call the mate again. !squad help prints every squad command.',
    } },
    { 'gear', 'dressing your squad', {
        '!squad give <item>  once, and every mate can wear it  |  !squad unlocked',
        '!squad equip <slot> <item> [equip slot]  |  !squad unequip <slot> <equip slot | all>  |  !squad gear <slot>',
        'Equip slots: head body hands legs feet main sub range ammo neck waist ear1 ear2 ring1 ring2 back',
        '!squad autoequip on | off  |  !squad gearlock <slot> [<equip slot> | all] [on | off]',
        '!squad weapon <slot> main <type>  |  !squad lockstyle <slot> <item>',
        '!startergear me | squad  basic level 1 gear  |  !squad spells  spells learned from scrolls',
    } },
    { 'fight', 'how your mates fight', {
        -- (2026-12-08) what a mate does is its Gambits Rule Set (the Stock set of its job when it has none): !squad ai,
        -- role, mode, sw and ws are gone
        'What a mate does in a fight is its Rule Set: /gambits (with none of its own it runs the Stock set of its job)',
        '!squad autoattack <slot> auto | on | off  normal attacks  |  !squad engage first | normal',
        '!squad range <slot> melee | close | near | mid | long | far | auto  |  !squad follow close | normal | far',
        '!squad restfight <slot> off | 10-90  |  !idle on | off  the whole squad stops',
        '!squad ruleset [slot] [number | off]  which Gambits Rule Set a mate follows  |  !squad reapply',
    } },
    { 'camp', 'camping and pulling', {
        '!squad camp  set a camp where you stand  |  !squad camp start  the first pull',
        '!squad camp off | pause | resume | status  |  !squad camp rest on | off',
        '!squad pull <slot> | me | <bot name>  |  !squad camp range <yalms>  |  !squad camp fight <5-20>',
        '!squad camp want <Monster_Name | any>  |  !squad camp levels <low> <high> | reset',
        '!squad camp opener auto | ranged | spell | provoke [slot]  how the puller opens',
    } },
    { 'chat', 'party chat orders (/p)', {
        '/p cure  |  /p cure me  |  /p cure ii Altair  |  /p Kasumi cure  |  /p all protect',
        '/p provoke (any job ability)  |  /p 2hr  |  /p all 2hr  |  /p raise <name>',
        '/p sleepga ii, /p dia, any nuke: on the monster you target',
        '/p d2 (warp ii, warp, go home)  |  /p tele holla | dem | mea | yhoat | altep | vahzl  |  /p escape',
        'Summoners: /p Ifrit  |  /p all Shiva  |  /p release  |  /p avatar auto',
        '/p !note <text>  a memory for your mates\' journal  |  /p release  dead bot players go home',
    } },
    { 'bots', 'bot players and the living world', {
        '!bots list  |  !bots online <n>  |  !bots on | off  |  !bots invites on | off  |  !bots story <Name>',
        '!bots party  |  !bots gambit <Name> <Rule Set | off>  |  !bots set <Name> role ... | range ...',
        '!crowd  |  !crowd on | off | count  |  !crowd mark fish  |  !crowd unmark',
        '!extras  the living-world switches  |  !extras <name> on | off  |  !extras all on | off',
        '!rse <race | own>  |  !rse day  |  shout "need tele holla" and a bot White Mage may answer',
    } },
    { 'me', 'your character', {
        '!hardcore  your run: mode, rates and milestones  |  /hcicons  the mode shields beside names',
        '!mounts  the mounts you have and how to earn the rest  |  /mount  ride one',
        '!choco  call your raised chocobo or send it home  |  !choco ride | stable | home',
        '!dropsub  Randomized only: take your support job off (Mog House or a Nomad Moogle)',
        '!deliverybox  everything waiting in your delivery box at once',
        '!merits up <name> [n]  |  !merits down <name>  |  !merits <name>  raise past the era limits with Expanded merit caps (Mog House)',
        '!squadgearfix [yes]  after "Squad gets all gear" was on: take off what your squad wears but was never given',
        '!betagifts  any Forever gift you are missing (shirt, patch, track pants, gloves)',
        '!skip <nation | rank | fame | zilart | promy | cop | toau | all> [yes]  skip story steps (not Hardcore)',
    } },
    { 'addons', 'add-on commands (no "!")', {
        '/menu  the Squads menu  |  /sq  the Squad tab  |  /sq sheet <slot>  |  /menu scale <0.75-3>',
        '/gambits (or /gv2)  the Gambits window  |  /gambits on | off  |  /autobox  |  /fm',
        '/venture  the Ventures window  |  /venture size 1.5-4  |  /venture sound | music | volume 0-100',
        '/tm  Tetra Master  |  /tm play easy | normal | hard  |  /tm scale 1-4',
        '/cb  Crystal Boy  |  /vanasync open  |  /port  the FFXIPort window (if installed)',
        '/weather (or /wx)  Biscuit\'s weather window  |  /sqtrade  give gear and scrolls to your squad  |  /sqexp  squad exp bars',
    } },
    { 'new', 'new in ' .. NEW_IN, {
        '!help  this list  |  !help hint off  stops the reminder at log in',
        '!mounts  your mounts: earned from drops, NMs, battlefields and milestones, ridden with /mount',
        '!squad random on  Randomized: fills every free squad slot with a new mate, each on its own job',
        '!choco  your raised chocobo follows you  |  /weather  live weather and forecasts (add-on, off by default)',
        '!mobinfo  for add-ons: monster levels and checks',
    } },
    { 'gm', 'GM commands (GM characters only)', {
        'GM commands start with ! too, e.g. !pos, !zone, !additem, !addkeyitem, !setplayerlevel, !exec.',
        '!homepoints [name] [all]  unlock every Home Point crystal for a character (all: also expansions switched off)',
        'The full list with examples is in the Discord\'s #gm-commands channel.',
        'A Limit Break done by command: !exec player:setLevelCap(55)  (60, 65, 70, 75 for the later ones)',
    }, gmOnly = true },
}

local function say(player, text)
    player:printToPlayer(text, CH)
end

local function isGM(player)
    local ok, level = pcall(function() return player:getGMLevel() end)
    return ok and (tonumber(level) or 0) > 0
end

local function topicList(player)
    local names = {}
    for _, t in ipairs(TOPICS) do
        if not t.gmOnly or isGM(player) then
            names[#names + 1] = t[1]
        end
    end

    return table.concat(names, ', ')
end

local command = {}
command.cmdprops = { permission = 0, parameters = 'ss' }

command.onTrigger = function(player, word, arg)
    word = string.lower(tostring(word or ''))
    arg = string.lower(tostring(arg or ''))

    if word == 'hint' then
        if arg == 'off' then
            player:setCharVar(HINT_OFF, 1)
            say(player, '[Help] The reminder at log in is off. !help still works any time.')
        elseif arg == 'on' then
            player:setCharVar(HINT_OFF, 0)
            say(player, '[Help] The reminder at log in is on.')
        else
            say(player, '[Help] !help hint off | on')
        end

        return
    end

    if word ~= '' then
        for _, t in ipairs(TOPICS) do
            if t[1] == word and (not t.gmOnly or isGM(player)) then
                say(player, string.format('[Help] %s: %s', t[1], t[2]))
                for _, line in ipairs(t[3]) do
                    say(player, '  ' .. line)
                end

                return
            end
        end

        say(player, string.format('[Help] No topic "%s". Topics: %s', word, topicList(player)))
        return
    end

    say(player, '[Help] Type !help <topic> for its commands. <slot> is the mate\'s number from !squad.')
    say(player, '[Help] Topics: ' .. topicList(player))
    say(player, '[Help] New in ' .. NEW_IN .. ': !help new  |  Everything with examples: ' .. GUIDE)
end

xi.module.registerCommand('help', command)

m:addOverride('xi.player.onGameIn', function(player, firstLogin, zoning)
    super(player, firstLogin, zoning)

    if zoning then
        return
    end

    pcall(function()
        if player:getCharVar(HINT_OFF) == 0 then
            player:timer(6000, function(p)
                say(p, '[XI: Forever Offline] Type !help for the list of commands (!help new for this update\'s). !help hint off hides this line.')
            end)
        end
    end)
end)

return m
