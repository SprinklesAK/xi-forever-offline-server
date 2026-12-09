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
  `squad_engage.h`, bound to Lua as `SquadOrderedTarget`, `SquadFightOnTarget`, `SquadCampFocus`, `SquadCampFightRadius`,
  `SquadJoinsFight` and `SquadEngageDelayPassed`. Change the rule there, not in a copy.
- Where members stand is one spacing service, `squad_spacing.h` (`squad::spacing`): the companions of the party in party
  order (`Companions`: the party's characters, then the trusts), their slot (`SlotOf`), where a body is headed (`PendingSpot`:
  a trust's path end, a bot's reservation from bots.cpp), the chosen position spot (`ChosenSpot`: behind, TA partner, with
  you), the camp hold spot (`CampSpot`). The trust controller calls it; bots.cpp counts the mates' spots (`TrustSpots`) in its
  occupancy; bots.lua calls `SquadPositionSpot`, `SquadCampSpot` and `SquadFollowDistance` (follow distances live in
  `squad_follow.h`), and joins the idle ring through `SQUAD_IDLEFUN.botRing`. A new spot or spacing rule goes there, counting
  every body of the party, never `PTrusts` alone.
- A feature that is really for squad mates only (calling, gear, bags, ciphers, mounts) says so with the comment
  `(mates only)` on the line.
- `modules/custom/tests/test_member_layer.lua` fails when a squad or Gambits file gains a trust-only lookup. Keep it green.
  Lower a file's number in it when you move that file onto the member layer.
- Test a feature with a squad mate, with a bot in your party, and with yourself under `!gambits on`.
