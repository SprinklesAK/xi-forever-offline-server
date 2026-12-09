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

#include "gambits_stepin.h"
#include "squad_engage.h"

#include "ai/ai_container.h"
#include "ai/controllers/player_controller.h"
#include "ai/controllers/trust_controller.h"
#include "common/earth_time.h"
#include "entities/char_entity.h"
#include "entities/mob_entity.h"
#include "gambits_host.h"
#include "squad_threat.h"
#include "utils/battleutils.h"
#include "utils/charutils.h"

#include <vector>

namespace squad::engage
{

namespace
{

// the low 32 bits of the tick clock in ms (a local var is 32 bits; the difference of two such values stays right)
auto Stamp(const timer::time_point now) -> uint32
{
    return static_cast<uint32>(std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count());
}

} // namespace

auto OrderedTarget(CCharEntity* PMaster) -> CBattleEntity*
{
    if (PMaster == nullptr)
    {
        return nullptr;
    }

    const uint32 targid = PMaster->GetLocalVar("SQUAD_ATTACK_TARGET");
    if (targid == 0)
    {
        return nullptr;
    }

    const uint32 now  = earth_time::timestamp();
    const uint32 seen = PMaster->GetLocalVar("SQUAD_ATTACK_SEEN");
    auto*        PMob = dynamic_cast<CMobEntity*>(PMaster->GetEntity(static_cast<uint16>(targid), TYPE_MOB));
    if (PMob == nullptr || PMob->isDead() || PMob->status == xi::Status::Disappear || PMob->allegiance != xi::Allegiance::Mob ||
        PMaster->isDead() || PMaster->GetLocalVar("SQUAD_ATTACK_ZONE") != static_cast<uint32>(static_cast<uint16>(PMaster->getZone())) ||
        now > seen + OrderStaleSec || distance(PMob->loc.p, PMaster->loc.p) > OrderLeash)
    {
        PMaster->SetLocalVar("SQUAD_ATTACK_TARGET", 0);
        return nullptr;
    }

    PMaster->SetLocalVar("SQUAD_ATTACK_SEEN", now);
    return PMob;
}

auto FightOnTarget(CCharEntity* PMaster, const CBattleEntity* PMember) -> CBattleEntity*
{
    if (PMaster == nullptr || PMember == nullptr || PMaster->isDead() || PMaster->PAI->IsEngaged() ||
        charutils::GetCharVar(PMaster, "SQUAD_FIGHT_ON") == 0 ||
        PMaster->GetLocalVar("SQUAD_FIGHT_ON_HOLD") > earth_time::timestamp()) // (!squad stop: called off for 30 s)
    {
        return nullptr;
    }

    if (gambits::CampCentreOf(PMember).has_value())
    {
        return nullptr; // (a camp has its own fight rules)
    }

    const auto            foes = CTrustController::PartyFoes(PMaster, PMaster->loc.p, squad::threat::FightOnRadius);
    std::vector<uint32_t> ids;
    ids.reserve(foes.size());
    for (const auto* PFoe : foes)
    {
        ids.push_back(PFoe->id);
    }

    const auto* PNow = PMember->GetBattleTarget();
    const auto  nowId = [&]() -> uint32_t
    {
        if (PNow == nullptr)
        {
            return 0;
        }

        return PNow->id;
    }();
    const auto pick = squad::threat::FightOnPick(nowId, ids.data(), static_cast<int>(ids.size()));
    for (auto* PFoe : foes)
    {
        if (PFoe->id == pick)
        {
            return PFoe;
        }
    }

    return nullptr;
}

auto CampFightRadius(CCharEntity* PMaster) -> float
{
    if (PMaster == nullptr)
    {
        return CampFightMost;
    }

    // (2026-12-08, audit P4) asked several times a tick for every member at a camp: the stored value is read once per player
    // and tick (0.4 s); a change with !squad camp fight shows within that time. The map server runs its ticks on one thread.
    static uint32            lastMaster = 0;
    static timer::time_point lastAt{};
    static float             lastValue = CampFightMost;
    const auto               now       = timer::now();
    if (PMaster->id == lastMaster && now - lastAt < 400ms)
    {
        return lastValue;
    }

    const int32 own = charutils::GetCharVar(PMaster, "SQUAD_CAMP_FIGHT");
    lastMaster      = PMaster->id;
    lastAt          = now;
    lastValue       = [&]
    {
        if (own >= 5 && own <= 20)
        {
            return static_cast<float>(own);
        }

        return CampFightMost;
    }();
    return lastValue;
}

auto CampFocus(CCharEntity* PMaster, const position_t& camp) -> CBattleEntity*
{
    if (PMaster == nullptr)
    {
        return nullptr;
    }

    const auto targid = PMaster->GetLocalVar("SQUAD_CAMP_FOCUS");
    if (targid == 0)
    {
        return nullptr;
    }

    auto* PMob = dynamic_cast<CMobEntity*>(PMaster->GetEntity(static_cast<uint16>(targid), TYPE_MOB));
    if (PMob == nullptr || PMob->isDead() || PMob->status == xi::Status::Disappear || !PMob->PAI->IsEngaged() ||
        distance(PMob->loc.p, camp) > CampFightRadius(PMaster))
    {
        return nullptr;
    }

    return PMob;
}

auto JoinsMasterFight(CCharEntity* PMaster, const CBattleEntity* PMember, const timer::duration window, const bool waitingOnTarget) -> bool
{
    if (PMaster == nullptr || PMember == nullptr || !PMaster->PAI->IsEngaged() || PMaster->GetBattleTarget() == nullptr)
    {
        return false;
    }

    if (waitingOnTarget)
    {
        return true; // (2026-11-21, Jon Tanta: the swing window closed during the engage delay and the wait started over)
    }

    // NOTE: charvars are now cached, this is essentially a localvar read now.
    switch (charutils::GetCharVar(PMaster, "TrustEngageType"))
    {
        case 1: // the player engages a monster, no melee swing required
        {
            return true;
        }
        case 0: // nothing set
        {
            // (XI: Forever Offline, 2026-11-22, the user: "when you press attack it will send your squad to attack even if you
            // don't hit them, so mages can do this apart") for members playing by the squad's rules nothing set means "as soon
            // as you engage". The retail rule below is !squad engage normal, which sets 2.
            if (battleutils::PlaysBySquadRules(PMember))
            {
                return true;
            }

            [[fallthrough]];
        }
        default: // !squad engage normal, or something invalid: retail, the player engages and swings
        {
            auto* PController = dynamic_cast<CPlayerController*>(PMaster->PAI->GetController());
            return PController != nullptr && PController->getLastAttackTime() > timer::now() - window;
        }
    }
}

auto EngageDelayPassed(CBattleEntity* PMember, const CBattleEntity* PTarget, const timer::time_point now) -> bool
{
    const uint32 delayMs = PMember->GetLocalVar("SQUAD_ENGAGE_DELAY");
    if (delayMs == 0 || PTarget == nullptr)
    {
        return true;
    }

    EngageWaitStart(PMember, PTarget, now);
    return Stamp(now) - PMember->GetLocalVar("SQUAD_ENGAGE_WAIT_MS") >= delayMs;
}

void EngageWaitStart(CBattleEntity* PMember, const CBattleEntity* PTarget, const timer::time_point now)
{
    if (PTarget == nullptr || PMember->GetLocalVar("SQUAD_ENGAGE_WAIT") == PTarget->id)
    {
        return;
    }

    PMember->SetLocalVar("SQUAD_ENGAGE_WAIT", PTarget->id);
    PMember->SetLocalVar("SQUAD_ENGAGE_WAIT_MS", Stamp(now));
}

void EngageWaitReset(CBattleEntity* PMember)
{
    PMember->SetLocalVar("SQUAD_ENGAGE_WAIT", 0);
}

auto EngageWaitingOn(const CBattleEntity* PMember, const CBattleEntity* PTarget) -> bool
{
    return PTarget != nullptr && PMember->GetLocalVar("SQUAD_ENGAGE_WAIT") != 0 && PMember->GetLocalVar("SQUAD_ENGAGE_WAIT") == PTarget->id;
}

} // namespace squad::engage
