/*
===========================================================================

  Copyright (c) 2026 LandSandBoat Dev Teams

  This program is free software: you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation, either version 3 of the License, or
  (at your option) any later version.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program.  If not, see http://www.gnu.org/licenses/

===========================================================================
*/

#pragma once

#include "common/cbasetypes.h"
#include "common/timer.h"
#include "common/types/position.h"

#include <chrono>

class CBattleEntity;
class CCharEntity;

namespace squad::engage
{

// XI: Forever Offline (2026-12-09, unification phase 4b) when a member of the player's party joins a fight, and which monster:
// one decision for a squad mate (CTrustController) and a bot (bots.lua, through the Squad* bindings in squad.cpp), so the two
// stop drifting. Every function reads the player's own settings and orders (his local and char vars).

constexpr float  OrderLeash      = 60.0f; // !squad attack: the order ends when its monster is farther than this from the player
constexpr uint32 OrderStaleSec   = 15;    // ...or nobody looked at it for this long (each look renews SQUAD_ATTACK_SEEN)
constexpr float  CampFightMost   = 20.0f; // the camp's fight radius: the default and the most (!squad camp fight 5-20)
constexpr auto   SwingWindow     = std::chrono::seconds(1); // !squad engage normal: the player's melee swing counts this long for a squad mate

// FFXI Offline squad (2026-11-22, Hasuko: "I'm a WHM. I shouldn't have to pull my weapon"): !squad attack sends the party at the
// player's target without the player engaging. squad.lua writes the monster's targid, the zone and the time into the player's
// local vars SQUAD_ATTACK_TARGET / _ZONE / _SEEN. This returns that monster while the order stands (and renews _SEEN), and
// drops the order when the monster is dead, gone or charmed, the player is dead or in another zone, the monster is farther than
// OrderLeash from the player, or nobody looked at the order for OrderStaleSec.
// The local vars of an attack order on the player: !squad attack's (SquadOrder, squad mates and bots follow it), or the party chat
// "attack" to the bots (BotOrder, bots.lua xi.bots.partyOrder: bots only, so a chat line never sends the squad mates in).
struct OrderVars
{
    const char* target;
    const char* zone;
    const char* seen;
};
constexpr OrderVars SquadOrder{ "SQUAD_ATTACK_TARGET", "SQUAD_ATTACK_ZONE", "SQUAD_ATTACK_SEEN" };
constexpr OrderVars BotOrder{ "BOTS_ATTACK_TARGET", "BOTS_ATTACK_ZONE", "BOTS_ATTACK_SEEN" };
auto OrderedTarget(CCharEntity* PMaster, const OrderVars& vars = SquadOrder) -> CBattleEntity*;

// (2026-11-30, the owner: "fight on without me") with the player's char var SQUAD_FIGHT_ON (!squad fighton), a member outside a
// camp keeps fighting when the player sheathes and joins a monster fighting the party (PartyFoes) within
// squad::threat::FightOnRadius of the player; the one it fights first while that one is still on the party. Never a monster
// nobody touched; not after !squad stop (SQUAD_FIGHT_ON_HOLD), not while the player fights, not for a member at a camp.
auto FightOnTarget(CCharEntity* PMaster, const CBattleEntity* PMember) -> CBattleEntity*;

// XI: Forever Offline (2026-12-08, Discord Jaymz: "pulls don't reach camp") how close to the camp spot a monster must be for the
// camp to fight it: the player's char var SQUAD_CAMP_FIGHT (5-20, !squad camp fight), else CampFightMost
auto CampFightRadius(CCharEntity* PMaster) -> float;

// (2026-12-01, Discord Josh / FalconX51) the monster the camp fights first: the one the puller brought (SQUAD_CAMP_FOCUS on the
// player, its targid), while it is alive, fighting and within the camp's fight radius
auto CampFocus(CCharEntity* PMaster, const position_t& camp) -> CBattleEntity*;

// !squad engage (the player's char var TrustEngageType) for a member not yet in the player's fight: does it join now?
//   1: as soon as the player engages; 0 (nothing set): the same for members playing by the squad's rules (the retail rule
//   below for other trusts); 2 (!squad engage normal) and anything else: after the player's melee swing (within `window`), or
//   while an engage delay already runs for the player's target (waitingOnTarget)
auto JoinsMasterFight(CCharEntity* PMaster, const CBattleEntity* PMember, timer::duration window, bool waitingOnTarget) -> bool;

// !squad delay (the member's local var SQUAD_ENGAGE_DELAY, ms): true once the member waited that long for this monster. The wait
// is kept on the member (SQUAD_ENGAGE_WAIT: the monster's id, SQUAD_ENGAGE_WAIT_MS: when it began), so a mate's controller and
// bots.lua keep it the same way. A new monster starts it again.
auto EngageDelayPassed(CBattleEntity* PMember, const CBattleEntity* PTarget, timer::time_point now) -> bool;
// the wait for this monster begins now, unless it already runs for it
void EngageWaitStart(CBattleEntity* PMember, const CBattleEntity* PTarget, timer::time_point now);
// no wait runs (the player stopped fighting, nothing to fight)
void EngageWaitReset(CBattleEntity* PMember);
// a wait runs for this monster
auto EngageWaitingOn(const CBattleEntity* PMember, const CBattleEntity* PTarget) -> bool;

} // namespace squad::engage
