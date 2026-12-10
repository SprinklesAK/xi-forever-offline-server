# Squad members: mates, bots and the player (XI: Forever Offline)

Squad and Gambits features act on **members**, not on trusts. Since the unified gambits work, one engine runs three kinds of
party member, and every squad or Gambits feature has to work for all three unless it is truly about squad mates:

| Kind | What it is | Its settings live under |
|---|---|---|
| mate | a squad mate (a trust with a squad record) | its mate id |
| bot | a bot player in your party (a real character, account 21000000 and up) | its character id |
| me | the player itself with `!gambits on` | `xi.squad.MEMBER_ID_ME` |

## Rules for new code

- Find members through `modules/custom/lua/squad_members.lua`:
  - `members.records(player)` for the list;
  - `members.find(player, arg)` for a slot, name, bot id or "me";
  - `members.entity(player, rec)` for the one test of "here";
  - `members.present(player)` for everyone here.

  Do not scan `getPartyWithTrusts()` for `xi.objType.TRUST`, read `SQUAD_ID`, or call `GetSquad`, `squadTrusts`, `mateOut` or `findMate` in a new feature.
- Code that is handed a member's entity alone (an engine listener, a tick) asks the member layer for its facts:
  `members.idOf(entity)` (its settings id), `members.ownerOf(entity)` (whose settings it plays by),
  `members.isCharacter(entity)` (a bot or you: real items and real job abilities), `members.carried(entity)` and
  `members.useCarried(entity, itemId)` (a bot's own bag). The squad's Summoner, pet command, Puppetmaster, Use item,
  medicine and juice code runs this way for squad mates and bots alike; never read `SQUAD_ID` or `getMaster()` there.
- To ask whether an entity plays by the squad's rules (reach, area sizes, role songs and rolls, position-free abilities),
  use `entity:playsBySquadRules()` in Lua and `battleutils::PlaysBySquadRules` in C++. Never `objtype == TYPE_TRUST` or
  `isSquadMate()` for a rule.
- Engine code (`gambits_container.cpp`) asks its host (`gambits_host.h`). It does not cast to `CTrustEntity`, and it does not loop over `PMaster->PTrusts`.
  - A fact of the owner (out of place, camp centre, resting, walking a path) is a host method; the engine decides with it.
  - A loop over the other members is `ForPartyWithTrusts`, and what another member's engine knows comes from
    `gambits::ContainerOf(member)` (its spells: `Spells()`).
  - Reach and area sizes follow `SquadRules()` (`battleutils::PlaysBySquadRules`: mates and bots, never the player); the engine's
    own companion features (TP rule hold, request hold, reaction pass) run for every engine-run member.
  - A bot account is `battleutils::IsBotAccount`; never write 21000000.
- A decision both controllers make lives once in C++ and bots.lua calls its binding: the area-buff step-in is
  `gambits::stepin::Walker` (the controller supplies only the walk), and when to join a fight and which monster
  (`!squad attack`, `!squad fighton`, the camp focus and fight radius, `!squad engage`, `!squad delay`) is
  `squad_engage.h`, bound to Lua as `SquadOrderedTarget`, `SquadBotOrderedTarget`, `SquadFightOnTarget`, `SquadCampFocus`,
  `SquadCampFightRadius`, `SquadJoinsFight`, `SquadEngageDelayPassed` and `SquadEngageWaitReset`. Change the rule there, not
  in a copy. bots.lua calls these bindings directly: the Lua and the map server ship together, so there is no fallback for an
  older map server and no Lua copy of a rule.
- The party chat "attack" / "stop" to the bots is the bots' own order (`BOTS_ATTACK_*`, read through `SquadBotOrderedTarget`);
  `!squad attack` (`SQUAD_ATTACK_*`) is the order squad mates and bots both follow. A chat line to the bots never moves the
  squad mates.
- Where members stand is one spacing service, `squad_spacing.h` (`squad::spacing`): the companions of the party in party
  order (`Companions`: the party's characters, then the trusts), their slot (`SlotOf`), where a body is headed (`PendingSpot`:
  a trust's path end, a bot's reservation from bots.cpp), the chosen position spot (`ChosenSpot`: behind, TA partner, behind the tank, with
  you) and the whole chosen position step of a fight tick (`PlaceChosen`: the hold while the monster is on it, the detour hold,
  `SQUAD_POS_STATE`), the camp hold spot (`CampSpot`). The trust controller calls it; bots.cpp counts the mates' spots (`TrustSpots`) in its
  occupancy; bots.lua calls `SquadPositionSpot`, `SquadCampSpot` and `SquadFollowDistance` (follow distances live in
  `squad_follow.h`), and joins the idle ring through `SQUAD_IDLEFUN.botRing`. A new spot or spacing rule goes there, counting
  every body of the party, never `PTrusts` alone.
- A feature that is really for squad mates only (calling, gear, bags, ciphers, mounts) says so with the comment
  `(mates only: <why>)` on the line. The reason is required: a bare `(mates only)` fails the guard.
- `modules/custom/tests/test_member_layer.lua` fails when a squad, Gambits or bots file (`squad*.lua`, `gambits*.lua`,
  `bots*.lua`) gains a trust-only lookup (a `TRUST` object type test, `getLocalVar('SQUAD_ID')` in either quote style,
  `isSquadMate`, `GetSquad`, `squadTrusts`, `summonedMate`, `mateOut`, `findMate`, `isTrust`). Keep it green. Lower a file's
  number in it when you move that file onto the member layer.
- Test a feature with a squad mate, with a bot in your party, and with yourself under `!gambits on`.

## Which member test to use

| Test | Language | True for | Use it for |
|---|---|---|---|
| `battleutils::PlaysBySquadRules(entity)` / `entity:playsBySquadRules()` | C++ / Lua | a squad mate, or a bot the gambit engine runs | the squad's game rules: reach, area sizes, role songs and rolls, position-free abilities, who an area buff or a step-in waits for |
| `CGambitsContainer::CompanionRules()` | C++ (engine, private) | `SquadRules()` of the host, or any character the engine runs (the player under `!gambits` too) | the engine's own companion features: TP rule hold, request hold, reaction pass, the out-of-place wait, leaving Protectra to a higher tier |
| `gambits::castpolicy::IsCompanionCaster(entity)` | C++ | any trust (retail ones too), or a character while its engine is on | the cast policy's "another caster already casts it" gate (`castpolicy::Aim`): wider on purpose, so a mate or bot never doubles a retail trust's cures |
| `squad::spacing::IsCompanion(entity)` | C++ | any trust, or a bot account | spacing: a body the party moves by itself (never a real player); slots, declump, camp and position spots |
| `battleutils::IsBotAccount(entity)` | C++ | a character on a bot account | a bot as such (its pet, its packets); never write 21000000 |
| `gambits::ContainerOf(entity) != nullptr` | C++ | a trust, or a character while its engine is on | "does an engine run it", and what that engine knows (its spells, its rules) |
| `members.engineOn(entity)` | Lua | a trust, or a character with `getGambitsEnabled()` | whether the engine runs it now (a setting reaches it at once or later) |
| `members.isSquadMember(entity)` | Lua | `playsBySquadRules()` | the squad's rules in Lua, as above |
| `members.isCharacter(entity)` | Lua | a bot or the player | real items, real job abilities, its own bag |

## Local vars shared between C++ and Lua

Times are `os.time()` seconds unless the unit says otherwise. A local var lives as long as its entity is in the zone.

| Var | On | Writer(s) | Reader(s) | Units / values | Lifetime |
|---|---|---|---|---|---|
| `SQUAD_ATTACK_TARGET` / `_ZONE` / `_SEEN` | the player | squad.lua (`!squad attack`, `!squad stop`); `squad_engage.cpp` OrderedTarget renews `_SEEN`, clears `_TARGET` | `squad_engage.cpp` (mates through their controller, bots through `SquadOrderedTarget`) | monster targid, zone id, seconds | until stale (15 s unseen), the monster is gone or 60 yalms away |
| `BOTS_ATTACK_TARGET` / `_ZONE` / `_SEEN` | the player | bots.lua `xi.bots.partyOrder` ("attack", "stop"), `xi.bots.squadOrder` ("stop") | `squad_engage.cpp` through `SquadBotOrderedTarget` (bots only) | as above | as above |
| `SQUAD_FIGHT_ON_HOLD` | the player | squad.lua (`!squad stop`) | `squad_engage.cpp` FightOnTarget | seconds (until) | 30 s |
| `SQUAD_CAMP_FOCUS` | the player | squad.lua, bots.lua (the puller) | `squad_engage.cpp` CampFocus | monster targid | until that monster is out of the fight |
| `SQUAD_GATHER` | the player | `gambits_stepin.cpp` | trust controller, bots.lua | seconds (until) | 3 to 5 s, renewed while a step-in runs |
| `SQUAD_ENGAGE_DELAY` | a member | squad.lua (rule build, `!squad delay`) | `squad_engage.cpp` | ms | while the member is out |
| `SQUAD_ENGAGE_WAIT` / `_WAIT_MS` | a member | `squad_engage.cpp` (EngageWaitStart / EngageWaitReset; bots through `SquadEngageDelayPassed` / `SquadEngageWaitReset`) | `squad_engage.cpp` | monster id; low 32 bits of the tick clock in ms | until the player stops fighting and nothing else is fought |
| `SQUAD_REQ_HOLD` | a member | squad_requests.lua `R.holdRules` / `R.releaseRules` only (squad mates and bots) | `gambits_container.cpp` RequestHold, `gambit_char_controller.cpp`, bots.lua (no rest, no re-sit) | seconds (until) | 3 s, renewed each second while the member waits for, casts, walks in for or steps in for a request's cast, until it is checked; let go when the request is done |
| `GAMBIT_CLAIM_SPELL` / `_FAMILY` / `_BY` / `_UNTIL` | the target | squad_requests.lua `R.claimTarget` only (through `R.claim` and the request executor `step`, squad mates and bots) | `gambits_cast_policy.cpp` | spell id, family, caster id, seconds (until) | 4 s, renewed each second for every target of a request still to be cast or checked; the cast time + a pad once cast; let go when it fails |
| `GAMBIT_STEPIN` / `_AT` | a character | `gambits_stepin.cpp` Walker | bots.lua (`xi.bots.steppingIn`: the walk) | spell id; seconds | while an area spell waits for the step-in (dropped while a request holds the rules, unless it is that request's own area spell) |
| `SQUAD_DEFER_SPELL` / `_STATE` / `_WHY` | a member | `gambits_stepin.cpp` (Walker, Approach, Report; squad.cpp trySquadCast through it) | squad_requests.lua | spell id, `squad_cast_approach.h` State / Why | until the next result |
| `GAMBIT_APPROACH` / `_STOP` / `_AT` | a bot | `gambit_char_controller.cpp` (`gambits_stepin.cpp` Approach: a party chat request's walk in) | bots.lua (`xi.bots.approaching`: the walk) | target id; yalms * 10 to stop at; seconds | while the walk in runs (renewed each tick) |
| `SQUAD_POSITION` | a member | squad.lua (`!squad position`, rule build) | trust controller, `squad_spacing.cpp`, bots.lua | 0 normal, 1 behind, 2 TA partner, 3 with you | while the member is out |
| `SQUAD_POS_STATE` / `_ARC` | a member | `squad_spacing.cpp` PlaceChosen, trust controller (thief) | squad.lua (`!squad position <slot>`) | `squad_position.h` State; arc index + 1 | each fight tick |
| `SQUAD_POS_RANGED` | a bot | `SquadPositionSpot` binding | `squad_spacing.cpp` ChosenSpot (its peers) | 0 melee, 1 ranged | each fight tick |
| `SQUAD_POS_DETOUR` / `SQUAD_POS_AT` | a squad mate | trust controller PositionTick | `squad_spacing.cpp` PlaceChosen, trust controller | tick clock seconds | 6 s (detour hold) |
| `SQUAD_PULL_PHASE` / `SQUAD_PULL_TARGET` | the puller | squad.lua, bots.lua | trust controller, `gambits_stepin.cpp` | 1 out, 2 back, 0 none; monster targid | while the pull runs |
| `SQUAD_CAMP`, `SQUAD_CAMP_X` / `_Y` / `_Z` | a member | squad.lua `campApply` | `gambits_host.cpp` CampCentreOf, bots.lua | yalms * 100 + 10000000 | while the camp stands |
| `SQUAD_IDLE` | a member | squad_idle.lua | trust controller, bots.lua | 0 / 1 | until `!idle off` |
| `SQUAD_ITEM_USED`, `SQUAD_PACT_ACCEPTED`, `SQUAD_PET_DONE` | a member | the Lua listeners (squad_item_rule, squad_summoner, squad_pet_rule) | `gambits_container.cpp`, read right after triggering the listener | 1 = started (a bot's item: the packet went out; the line about it waits for the bag, `members.whenUsed`) | one engine call |
| `GAMBIT_WALK_LEFT` | a bot | bots.cpp | `squad_spacing.cpp` Walking | path points left | while it walks |
| `GAMBIT_LEADER` | a bot | bots_party.lua | squad_members.lua `members.ownerOf` | character id | while the engine runs it |
| `GAMBIT_MANUAL_PAUSE` | the player | gambits_player.lua | `gambit_char_controller.cpp` PauseUntil | 0 / 1 | while `!gambits` is on |
| `SQUAD_PET_PICK` / `_LVL` | a member | squad.lua `squadPetId`, squad_summoner.lua | squad.lua | pet id; main level the pick was made at (a character picks again when it changed) | while the member is out |
