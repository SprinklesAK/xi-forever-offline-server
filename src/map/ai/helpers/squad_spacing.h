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
#include "common/types/position.h"

#include <optional>
#include <vector>

class CBattleEntity;
class CCharEntity;

// XI: Forever Offline (2026-12-09, unification phase 4c) one spacing service for the bodies of a party. Squad mates (the trust
// controller) and bots (bots.cpp movement, bots.lua through the Squad* bindings in squad.cpp) used to see only their own kind when
// they kept apart, chose a spot behind a monster, a ring or a camp spot, so a mate and a bot stood in each other. Every such
// choice now counts the whole party: the companions (squad mates, other trusts, bots) in party order (ForPartyWithTrusts: the
// party's characters first, then the trusts), so with squad mates alone every index and order is the one it was.
namespace squad::spacing
{

constexpr float CombatGap    = 1.5f; // in a fight: a companion closer than this to one earlier in the party steps aside
constexpr float NonCombatGap = 1.0f; // a non-combat follower (DoNonCombatTick) closer than this to another body sidesteps
constexpr float CampRadius   = 2.5f; // the camp hold spots: on a circle this far from the camp
constexpr uint8 CampSlots    = 5;    // ... five of them (a party has at most five companions)

// whose party a body is in: a trust's master, a character itself (nullptr for anything else)
auto PartyRoot(CBattleEntity* PBody) -> CCharEntity*;

// a squad mate, another trust or a bot: a body the party moves by itself (not a real player)
auto IsCompanion(const CBattleEntity* PBody) -> bool;

// The companions of PBody's party in party order, PBody among them, alive or not, in the party root's zone.
// (2026-12-09 review) built anew at each call: one walk of a party of at most 18 members. A member's tick asks it at most twice
// (its spot, then the declump), so it is not passed down the call chain.
auto Companions(CBattleEntity* PBody) -> std::vector<CBattleEntity*>;

// PBody's place among Companions(PBody), and how many there are (0 / 0 when it is not one of them)
struct Slot
{
    uint8 index = 0;
    uint8 count = 0;
};
auto SlotOf(CBattleEntity* PBody) -> Slot;

// is this body walking somewhere: a trust following a path, a bot with a path (bots.cpp publishes GAMBIT_WALK_LEFT)
auto Walking(const CBattleEntity* PBody) -> bool;

// Where a body is headed or holds a reservation (a bot's slot by a monster or in the follow line), as bots.cpp tells it
// (SetPendingSource, at module start); a trust's: the end of the path it follows. nullopt: nowhere in particular.
using PendingSource = auto (*)(const CBattleEntity* PBody) -> std::optional<position_t>;
void SetPendingSource(PendingSource source);
auto PendingSpot(const CBattleEntity* PBody) -> std::optional<position_t>;

// The spots of the trusts of PBody's party (PBody left out): where each stands, and where a walking one is headed. bots.cpp
// adds these to the characters it already keeps clear of, so a bot's slot is never on a squad mate.
auto TrustSpots(CBattleEntity* PBody) -> std::vector<position_t>;

// The camp hold spot of PBody: CampSlots spots CampRadius from the camp, by its slot among the companions. The caller checks it
// is walkable (else it takes the camp spot itself).
auto CampSpot(CBattleEntity* PBody, const position_t& camp) -> position_t;

// The chosen position (!squad position, squad_position.h) of PBody fighting PTarget for PMaster's party. melee: PBody fights next
// to the monster (else at `radius`, a caster or ranged member). The peers are every companion of the party, so a squad mate and a
// bot set to Behind take different arc spots, one TA partner spot is shared, and With you and Behind the tank count both kinds. A bot says whether
// it fights in melee through its local var SQUAD_POS_RANGED (written by the SquadPositionSpot binding).
struct Chosen
{
    int32                     state = 0;  // squad::position::State, for !squad position
    uint32                    arc   = 0;  // SQUAD_POS_ARC: the arc index + 1 (0: not in the arc)
    std::optional<position_t> spot;       // where to stand; nullopt: its usual place
    float                     slack = 0;  // how far from the spot before it moves
};
auto ChosenSpot(CCharEntity* PMaster, CBattleEntity* PBody, CBattleEntity* PTarget, bool melee, float radius) -> Chosen;

// A spot reached only by a long way round (a path longer than DetourRatio x the straight line: the far side of a ledge or a wall)
// is not taken: the member's controller writes the time into its local var SQUAD_POS_DETOUR (seconds), and the member keeps its
// usual place for DetourHoldSec before the spot is tried again.
constexpr float  DetourRatio   = 3.0f;
constexpr uint32 DetourHoldSec = 6;

// (2026-12-09 review) the whole chosen position step of one fight tick, the same for a squad mate (CTrustController::PositionTick)
// and a bot (the SquadPositionSpot binding): no choice (SQUAD_POSITION Normal) is StateNone; the enemy on a Behind / TA partner
// member keeps it where it fights (hold); else ChosenSpot, unless a detour hold runs (StateDetour, no spot). Writes the member's
// SQUAD_POS_STATE (and SQUAD_POS_ARC with an arc spot) for !squad position, after every check. nowSec: os.time() seconds.
struct Placement
{
    Chosen chosen;
    bool   hold = false; // the enemy is on it: it stands where it is (no spot, no usual distance keeping)
};
auto PlaceChosen(CCharEntity* PMaster, CBattleEntity* PBody, CBattleEntity* PTarget, bool melee, float radius, uint32 nowSec) -> Placement;

} // namespace squad::spacing
