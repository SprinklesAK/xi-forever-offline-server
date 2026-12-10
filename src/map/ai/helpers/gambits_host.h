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
#include "entities/entity_id.h"

#include <memory>
#include <optional>

class CAbility;
class CBaseEntity;
class CBattleEntity;
class CCharEntity;
class CMobSpellContainer;
class CTrustEntity;
enum class SpellID : uint16;

// XI: Forever Offline (unified gambits): the gambit engine (CGambitsContainer) decides which action its owner takes; a host
// tells it who the owner answers to, which spells it has, and performs the action. One engine, one host per kind of owner:
//   TrustHost: a trust or squad mate, exactly the expressions the engine used before (CTrustController, the mob spell list)
//   CharHost:  a character (a bot player in a real player's party, or the player), through CPlayerController
// The engine's rule logic is the same for both, so a rule behaves the same on a squad mate and on a bot.
namespace gambits
{

class CGambitsContainer;

class IGambitsHost
{
public:
    virtual ~IGambitsHost() = default;

    // the actions, as the owner's controller performs them; true when the action started
    virtual auto Cast(EntityId target, SpellID spellid) -> bool                                             = 0;
    virtual auto Ability(EntityId target, uint16 abilityid) -> bool                                         = 0;
    virtual auto RangedAttack(EntityId target) -> bool                                                      = 0;
    virtual auto WeaponSkill(EntityId target, uint16 wsid) -> bool                                          = 0;
    virtual auto MobSkill(EntityId target, uint16 skillid, std::optional<timer::duration> castTime) -> bool = 0;

    // the one at the top of the enmity list of the monster this owner fights (or its leader fights)
    virtual auto GetTopEnmity() const -> CBattleEntity* = 0;
    // a small number that staggers the owners of one party (100 ms each), so they do not all decide on the same tick
    virtual auto GetPartyPosition() const -> uint8 = 0;
    // a script holds a stock decision (trust_hold.h bits)
    virtual auto ScriptHolds(uint32 bit) -> bool = 0;
    // the real player this owner answers to: a trust's master; for a character, the real player of its party (or itself)
    virtual auto Master() const -> CCharEntity* = 0;
    // the spells the owner can cast now (a mob spell list; for a character, the spells it learned and may cast at its level)
    virtual auto Spells() -> CMobSpellContainer* = 0;
    // the ability's recast is running (by ability id, as the engine names abilities)
    virtual auto HasAbilityRecast(uint16 abilityId) const -> bool = 0;
    // the ability cannot be used yet because of a recast (shared groups and charges included where the owner has them)
    virtual auto IsAbilityOnRecast(CAbility* PAbility) const -> bool = 0;
    // the owner walks a path now (an animation rule waits)
    virtual auto IsFollowingPath() const -> bool = 0;
    // XI: Forever Offline (2026-12-09, unification phase 4) facts of this tick the engine decides with, the same for every owner:
    // on its way to its spot in a fight, further than OutOfPlaceYalms (a caster keeping its distance; never a melee member
    // closing on its monster): only its support rules act until it is there
    virtual auto OutOfPlace() const -> bool = 0;
    // the centre of the camp this owner holds (!squad camp: squad.lua campApply puts it on squad mates and on bots alike)
    virtual auto CampCentre() const -> std::optional<position_t> = 0;
    // resting in a fight: only its "Wake to act" rules run (a squad mate: Rest in fights; a character: seated, /heal)
    virtual auto Resting() const -> bool = 0;

    // the squad's rules apply to this owner (reach, area sizes, camp, Use item / Blood Pact / pet rules):
    // battleutils::PlaysBySquadRules, a squad mate or an engine-run bot; never the real player (also not under !gambits)
    virtual auto SquadRules() const -> bool = 0;

    // XI: Forever Offline (2026-12-09, unification phase 5a) a party chat request (squad.cpp trySquadCast / trySquadAbility), one
    // executor for every member that plays by the squad's rules. The cast and the ability as a request asks them: a character
    // seated to rest stands up for it, as for a "Wake to act" rule
    virtual auto RequestCast(EntityId target, SpellID spellid) -> bool       = 0;
    virtual auto RequestAbility(EntityId target, uint16 abilityid) -> bool   = 0;
    // free to start a request's action now (a character: the player's own checks and the lock after a spell; resting is no hold)
    virtual auto ReadyForRequest() const -> bool = 0;
    // the walk in to a request's target out of reach (gambits::stepin::Approach), and the step-in of an area spell under way
    virtual auto StartApproach(EntityId target, SpellID spellid) -> bool = 0;
    virtual auto Approaching() const -> bool                             = 0;
    virtual auto SteppingIn() const -> bool                              = 0;

    // called at the start of each engine tick (a character refreshes its spell list and weapon skills here)
    virtual void BeginTick(CGambitsContainer& /* container */)
    {
    }
};

// a trace line for each action the engine asks a host for, while the owner's local var GAMBIT_TRACE is not 0 (squad mates and
// characters alike: compare a rule on both). kind: "ma", "ja", "ws", "ra", "ms"; ok: the action started
void Trace(const CBattleEntity* POwner, const char* kind, uint32 id, EntityId target, bool ok);
// with GAMBIT_TRACE 2 or more: an action a host turned down before trying it, and why (a character's pre-checks)
void TraceRefusal(const CBattleEntity* POwner, const char* kind, uint32 id, EntityId target, const char* why);

// the host of a trust or squad mate: forwards to its CTrustController, reads its mob spell container (behaviour unchanged)
auto MakeTrustHost(CTrustEntity* PTrust) -> std::unique_ptr<IGambitsHost>;

// the camp squad.lua put on a member (SQUAD_CAMP, SQUAD_CAMP_X / _Y / _Z as yalms * 100 + 10000000), or nothing
auto CampCentreOf(const CBaseEntity* PMember) -> std::optional<position_t>;

// a squad mate walking to a spot further than this is out of place (IGambitsHost::OutOfPlace)
constexpr float OutOfPlaceYalms = 3.0f;

// the gambit engine of an entity: a trust's, or a character's while the engine runs it (CGambitCharController); else nullptr
auto ContainerOf(CBaseEntity* PEntity) -> CGambitsContainer*;

// XI: Forever Offline (2026-12-09, unification phase 5a) the host of a member that plays by the squad's rules (a squad mate, a
// bot the engine runs: battleutils::PlaysBySquadRules), for a party chat request; else nullptr (the player, a retail trust)
auto RequestHostOf(CBattleEntity* PMember) -> IGambitsHost*;

} // namespace gambits
