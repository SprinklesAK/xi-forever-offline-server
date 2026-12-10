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
#include "entities/entity_id.h"
#include "squad_cast_approach.h"

#include <chrono>
#include <functional>

class CBattleEntity;
class CCharEntity;
class CSpell;
enum class SpellID : uint16;

namespace gambits::stepin
{

using namespace std::chrono_literals;

// XI: Forever Offline (unified gambits, review #68 S3): the area-buff step-in, one decision for a squad mate (CTrustController)
// and a character the gambit engine runs (gambit_char_controller.cpp). A spell that helps everyone around its caster
// (Protectra, Shellra, the Bar spells; not songs) waits out of a fight while the leader, or a party member near the leader,
// stands outside it; the caster walks in and the party closes up around the leader (the leader's SQUAD_GATHER). It is cast
// once everyone stands inside it, or after WaitFor, from wherever the caster stands. In a fight there is no step-in.

constexpr float LeaderFar    = 40.0f; // yalms: a leader farther away (or in another area) ends the step-in
constexpr float MemberNear   = 25.0f; // yalms: a member farther from the leader (left behind) is not waited for
constexpr auto  MasterStill  = 3s;    // "Out of combat" rules wait until the leader stood still this long
constexpr int   GatherOnHold = 5;     // seconds of SQUAD_GATHER when the spell is first held back
constexpr int   GatherOnWalk = 4;     // seconds of SQUAD_GATHER renewed while the caster walks in

// true for a spell that spreads from its caster and is cast on the caster itself
auto IsAreaSelfSpell(const CSpell* PSpell, const CBattleEntity* PTarget, const CBattleEntity* PCaster) -> bool;

// after this long the spell is cast from where the caster stands (4 s if a fight began meanwhile, else 7 s)
auto WaitFor(bool fighting) -> timer::duration;

// the leader inside the spell and, out of a fight, every member of his party that is near the leader, alive, not fighting and
// not pulling: the squad mates, the bots the engine runs and the characters (retail trusts are not waited for)
auto Covers(const CBattleEntity* PCaster, CCharEntity* PLeader, float radius) -> bool;

// the party closes up around the leader for the next `seconds` (squad mates and bots read SQUAD_GATHER)
void Gather(CBattleEntity* PLeader, int seconds);

// XI: Forever Offline (2026-12-09, unification phase 4b) what the owner's controller does for the Walker: the only parts that
// differ between a squad mate (CTrustController: its path finder) and a character (gambit_char_controller.cpp: bots.lua walks
// it, reading GAMBIT_STEPIN)
struct Moves
{
    std::function<void(CCharEntity* PLeader)> walkIn; // one tick of the walk toward the leader (stop next to him)
    std::function<void()>                      stand;  // stop walking: the spell is cast now
    std::function<bool()>                      ready;  // free to start a spell this tick
    std::function<bool(SpellID)>               cast;   // the cast itself, on the caster (the Walker does not hold it again)
};

// The step-in, one state machine for every member that plays by the squad's rules (squad mates and bots): the cast of an
// area spell is held (Hold), the caster walks in and the party closes up (Tick), and the spell is cast once everyone the
// spell is for stands inside it (Covers: the leader and his party, squad mates, bots and characters alike), after WaitFor,
// or at once when a fight begins. Never at a camp (the member keeps its spot) and never in a fight. The outcome is written
// for a party chat request waiting on it (squad_cast_approach.h Var*), for mates and bots alike.
class Walker
{
public:
    // the area the spell covers when this owner casts it (the squad's: 20 yalms for Protectra, Shellra, the Bar spells), or 0
    // when there is no step-in for it now: not a member playing by the squad's rules, not an area spell on itself, at a camp,
    // the leader down, away or the owner itself, or a fight on
    static auto Radius(const CBattleEntity* POwner, const CCharEntity* PLeader, const CSpell* PSpell, const CBattleEntity* PTarget) -> float;

    // from the controller's cast: true when the spell is held back (the caster walks in first). The newest area spell asked
    // for is the one cast at the end; the wait counts from the first hold
    auto Hold(CBattleEntity* POwner, CCharEntity* PLeader, const CSpell* PSpell, const CBattleEntity* PTarget, SpellID spellid, timer::time_point now) -> bool;

    // every controller tick: true while a spell waits (this tick walked in, waited for the caster to be free, or cast it)
    auto Tick(CBattleEntity* POwner, CCharEntity* PLeader, timer::time_point now, const Moves& moves) -> bool;

    auto Waiting() const -> bool;

    // the waiting spell is given up (no cast, GAMBIT_STEPIN cleared: the walk stops); its rule asks again later
    void Clear(CBattleEntity* POwner);

private:

    SpellID           m_Spell{}; // (SpellID::None: nothing waits)
    timer::time_point m_Since{};
    bool              m_Casting{ false }; // (Tick's own cast: not held again)
};

// XI: Forever Offline (2026-12-09, unification phase 5a) what the owner's controller does for the Approach (a squad mate: its path
// finder; a character: bots.lua walks it, reading GAMBIT_APPROACH)
struct ApproachMoves
{
    std::function<void(CBattleEntity* PTarget, float stopAt)> walkTo;  // one tick of the walk toward the target, to stopAt yalms
    std::function<void()>                                       stand;   // stop walking (the walk ends, cast or not)
    std::function<bool()>                                       canMove; // it can walk now (speed above 0, not held in place)
    std::function<bool(SpellID)>                                ready;   // the spell can be paid for and is off its recast
    std::function<bool(EntityId, SpellID)>                      cast;    // the cast on the target
};

// XI: Forever Offline (B9, 2026-11-27; one walk for every member since 2026-12-09, unification phase 5a) a single-target spell
// asked for in party chat on someone out of its reach (a Raise on a body), out of a fight: the member walks in and casts
// (squad_cast_approach.h rules), a squad mate and a bot alike. One at a time. The outcome is written for the request waiting on
// it (squad_cast_approach.h Var*).
class Approach
{
public:
    // start walking toward `target` to cast `spellid` on it; false when another one is under way
    auto Start(CBattleEntity* POwner, const EntityId& target, SpellID spellid, timer::time_point now) -> bool;

    // one tick of the walk; everything is checked again before the cast. true while it walks (the rest of the tick waits)
    auto Tick(CBattleEntity* POwner, const CCharEntity* PLeader, timer::time_point now, const ApproachMoves& moves) -> bool;

    auto Waiting() const -> bool;

private:
    SpellID           m_Spell{}; // (SpellID::None: no walk)
    EntityId          m_Target{};
    timer::time_point m_Since{};
};

// the outcome for a party chat request waiting on a cast that did not start at once (squad_requests.lua reads these)
void Report(CBattleEntity* POwner, SpellID spellid, squad::castapproach::State state, squad::castapproach::Why why);

} // namespace gambits::stepin
