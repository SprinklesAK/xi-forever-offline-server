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

#include "squad_spacing.h"

#include "ai/ai_container.h"
#include "ai/helpers/pathfind.h"
#include "common/utils.h"
#include "data/enums/mob_mod.h"
#include "entities/char_entity.h"
#include "entities/mob_entity.h"
#include "entities/trust_entity.h"
#include "squad_position.h"
#include "utils/battleutils.h"

#include <cmath>

namespace squad::spacing
{

namespace
{

// (trust_controller.cpp TRUST_MOVEMENT_TYPE, the mob mod TrustDistance) a mate that stands still, or does not fight
constexpr int16 TrustNoMove    = -1;
constexpr int16 TrustNonCombat = -2;
constexpr int16 TrustMelee     = 0;

PendingSource g_pending = nullptr;

} // namespace

auto PartyRoot(CBattleEntity* PBody) -> CCharEntity*
{
    if (PBody == nullptr)
    {
        return nullptr;
    }

    if (PBody->objtype == TYPE_TRUST)
    {
        return dynamic_cast<CCharEntity*>(PBody->PMaster);
    }

    return dynamic_cast<CCharEntity*>(PBody);
}

auto IsCompanion(const CBattleEntity* PBody) -> bool
{
    return PBody != nullptr && (PBody->objtype == TYPE_TRUST || battleutils::IsBotAccount(PBody));
}

auto Companions(CBattleEntity* PBody) -> std::vector<CBattleEntity*>
{
    std::vector<CBattleEntity*> out;
    auto*                       PRoot = PartyRoot(PBody);
    if (PRoot == nullptr)
    {
        return out;
    }

    // clang-format off
    PRoot->ForPartyWithTrusts([&](CBattleEntity* PMember)
    {
        if (IsCompanion(PMember) && PMember->loc.zone == PRoot->loc.zone)
        {
            out.push_back(PMember);
        }
    });
    // clang-format on

    return out;
}

auto SlotOf(CBattleEntity* PBody) -> Slot
{
    const auto all = Companions(PBody);
    for (std::size_t i = 0; i < all.size(); ++i)
    {
        if (all[i] == PBody)
        {
            return { static_cast<uint8>(std::min<std::size_t>(i, 255)), static_cast<uint8>(std::min<std::size_t>(all.size(), 255)) };
        }
    }

    return {};
}

auto Walking(const CBattleEntity* PBody) -> bool
{
    if (PBody == nullptr)
    {
        return false;
    }

    if (PBody->objtype == TYPE_TRUST)
    {
        return PBody->PAI != nullptr && PBody->PAI->PathFind != nullptr && PBody->PAI->PathFind->IsFollowingPath();
    }

    return PBody->GetLocalVar("GAMBIT_WALK_LEFT") != 0;
}

void SetPendingSource(const PendingSource source)
{
    g_pending = source;
}

auto PendingSpot(const CBattleEntity* PBody) -> std::optional<position_t>
{
    if (PBody == nullptr)
    {
        return std::nullopt;
    }

    if (PBody->objtype == TYPE_TRUST)
    {
        if (Walking(PBody))
        {
            return PBody->PAI->PathFind->GetDestination();
        }

        return std::nullopt;
    }

    if (g_pending == nullptr)
    {
        return std::nullopt;
    }

    return g_pending(PBody);
}

auto TrustSpots(CBattleEntity* PBody) -> std::vector<position_t>
{
    std::vector<position_t> out;
    for (auto* POther : Companions(PBody))
    {
        if (POther == PBody || POther->objtype != TYPE_TRUST || POther->isDead())
        {
            continue;
        }

        out.push_back(POther->loc.p);
        if (const auto pending = PendingSpot(POther); pending.has_value())
        {
            out.push_back(pending.value());
        }
    }

    return out;
}

auto CampSpot(CBattleEntity* PBody, const position_t& camp) -> position_t
{
    // (the squad mates' CampHold since 2026-11: slot * 72 degrees; the slot now counts the bots of the party too)
    const float angle = static_cast<float>(SlotOf(PBody).index % CampSlots) * 2.0f * squad::position::Pi / static_cast<float>(CampSlots);
    position_t  spot  = camp;
    spot.x            = camp.x + CampRadius * std::cos(angle);
    spot.z            = camp.z + CampRadius * std::sin(angle);
    return spot;
}

auto ChosenSpot(CCharEntity* PMaster, CBattleEntity* PBody, CBattleEntity* PTarget, const bool melee, const float radius) -> Chosen
{
    namespace sp = squad::position;
    Chosen out;
    if (PMaster == nullptr || PBody == nullptr || PTarget == nullptr)
    {
        return out;
    }

    const auto mode = static_cast<int32>(PBody->GetLocalVar("SQUAD_POSITION"));
    const auto all  = Companions(PBody);

    // (2026-12-03, Discord Phenomffxi) With you: a spot next to the player, by its place among the companions set to With you
    if (mode == sp::WithYou)
    {
        int index = 0;
        for (auto* PMate : all)
        {
            if (PMate == PBody)
            {
                break;
            }

            if (PMate->GetLocalVar("SQUAD_POSITION") == sp::WithYou)
            {
                ++index;
            }
        }

        const auto spot = sp::WithYouSpot(PMaster->loc.p.x, PMaster->loc.p.z, rotationToRadian(PMaster->loc.p.rotation), index);
        position_t goal = PMaster->loc.p;
        goal.x          = spot.x;
        goal.z          = spot.z;
        out.state       = sp::StateWithYou;
        out.spot        = goal;
        out.slack       = sp::WithYouSlack;
        return out;
    }

    // (2026-12-10, Discord Frost; the owner: bots too) Behind the tank: on the line from the enemy through the one it attacks,
    // beyond that one, fanned out by its place among the companions set to Behind the tank on this enemy. No tank (the enemy is on
    // this member or on nobody, or its target is over TankReach away): its usual place.
    if (mode == sp::BehindTank)
    {
        const CBattleEntity* PTank = PTarget->GetBattleTarget();
        if (PTank == nullptr || PTank == PBody || !PTank->isAlive() || distance(PTank->loc.p, PTarget->loc.p) > sp::TankReach)
        {
            out.state = sp::StateNoTank;
            return out;
        }

        int index = 0;
        for (auto* PMate : all)
        {
            if (PMate == PBody)
            {
                break;
            }

            if (PMate->GetLocalVar("SQUAD_POSITION") == sp::BehindTank && PMate->GetBattleTarget() == PTarget)
            {
                ++index;
            }
        }

        const auto spot = sp::BehindTankSpot(PTarget->loc.p.x, PTarget->loc.p.z, PTank->loc.p.x, PTank->loc.p.z, radius, melee, index);
        if (!spot.has_value())
        {
            out.state = sp::StateNoTank;
            return out;
        }

        position_t goal = PTarget->loc.p; // (the enemy's height: the path finds the floor)
        goal.x          = spot->x;
        goal.z          = spot->z;
        out.state       = sp::StateBehindTank;
        out.spot        = goal;
        out.slack       = sp::RangedSlack;
        if (melee)
        {
            out.slack = sp::MeleeSlack;
        }

        return out;
    }

    const sp::Point enemy{ PTarget->loc.p.x, PTarget->loc.p.z };
    const float     facing = rotationToRadian(PTarget->loc.p.rotation);
    // (r3) the TA partner's spot: behind the enemy, turned towards the player (at most 60 degrees): always there in a fight
    const sp::Point partnerSpot = sp::PartnerSpot(enemy, facing, { PMaster->loc.p.x, PMaster->loc.p.z }, sp::PartnerDistance);

    // every companion of the party, in party order: who uses a position on this enemy, and of which kind
    std::vector<sp::Peer> peers;
    peers.reserve(all.size());
    for (auto* PMate : all)
    {
        const auto kind = [&]() -> std::pair<bool, bool> // (fighting this enemy, in melee)
        {
            if (const auto* PMob = dynamic_cast<const CMobEntity*>(PMate); PMob != nullptr && PMate->objtype == TYPE_TRUST)
            {
                const int16 dist = PMob->getMobMod(xi::MobMod::TrustDistance);
                return { PMate->isAlive() && PMate->GetBattleTarget() == PTarget && dist != TrustNoMove && dist != TrustNonCombat,
                         dist == TrustMelee };
            }

            // (a bot: engaged on this enemy; it fights in melee unless the binding said otherwise)
            return { PMate->isAlive() && PMate->PAI != nullptr && PMate->PAI->IsEngaged() && PMate->GetBattleTarget() == PTarget,
                     PMate->GetLocalVar("SQUAD_POS_RANGED") == 0 };
        }();

        peers.push_back({
            .self     = PMate == PBody,
            .mode     = static_cast<int>(PMate->GetLocalVar("SQUAD_POSITION")),
            .melee    = kind.second,
            .usable   = kind.first && PTarget->GetBattleTarget() != PMate,
            .fighting = kind.first,
        });
    }

    const auto place = sp::Place(peers, true);
    if (!place.positioned)
    {
        // (its usual place: the enemy is on it, or it is not fighting this enemy)
        out.state = [&]
        {
            if (PTarget->GetBattleTarget() == PBody)
            {
                return static_cast<int32>(sp::StateEnemyOnIt);
            }

            return static_cast<int32>(sp::StateOtherFoe);
        }();
        return out;
    }

    // the melee arc keeps off the TA partner's line while a TA partner fights the enemy, so only the partner is in line for the
    // player's Trick Attack
    const std::optional<float> avoid = [&]() -> std::optional<float>
    {
        if (melee && place.lineReserved)
        {
            return sp::OffsetOf(enemy, facing, partnerSpot);
        }

        return std::nullopt;
    }();
    const sp::Point spot = [&]
    {
        if (place.partner)
        {
            return partnerSpot;
        }

        return sp::BehindSpot(enemy, facing, radius, sp::ArcOffsetAvoiding(place.arcIndex, avoid));
    }();

    // a caster or ranged member keeps the enemy's target (usually the tank) within reach of a heal; else its usual place
    if (!melee)
    {
        const CBattleEntity* PTank = PTarget->GetBattleTarget();
        if (PTank != nullptr && sp::Distance(spot, { PTank->loc.p.x, PTank->loc.p.z }) > sp::TankReach)
        {
            out.state = sp::StateTankTooFar;
            return out;
        }
    }

    position_t goal = PTarget->loc.p; // (the enemy's height: the path finds the floor)
    goal.x          = spot.x;
    goal.z          = spot.z;
    out.spot        = goal;
    out.state       = sp::StatePartner;
    out.slack       = sp::RangedSlack;
    if (!place.partner)
    {
        out.state = sp::StateArc;
        out.arc   = static_cast<uint32>(place.arcIndex + 1);
    }

    if (melee)
    {
        out.slack = sp::MeleeSlack;
    }

    return out;
}

auto PlaceChosen(CCharEntity* PMaster, CBattleEntity* PBody, CBattleEntity* PTarget, const bool melee, const float radius, const uint32 nowSec)
    -> Placement
{
    namespace sp = squad::position;
    Placement out;
    if (PMaster == nullptr || PBody == nullptr || PTarget == nullptr)
    {
        return out;
    }

    const auto mode = static_cast<int32>(PBody->GetLocalVar("SQUAD_POSITION"));
    if (mode != sp::Behind && mode != sp::TaPartner && mode != sp::WithYou && mode != sp::BehindTank)
    {
        PBody->SetLocalVar("SQUAD_POS_STATE", sp::StateNone);
        return out;
    }

    // (2026-12-04, Discord Jaymz) the enemy on a Behind / TA partner / Behind the tank member: it stands still within reach (no usual melee
    // closing, no declump), and takes its spot again once the hate moves on (squad_position.h HoldsWhileHated)
    const float reach = [&]
    {
        if (melee)
        {
            return PBody->GetMeleeRange(PTarget);
        }

        return radius + sp::RangedSlack; // (a swing still lands)
    }();
    if (sp::HoldsWhileHated(mode, PTarget->GetBattleTarget() == PBody, distance(PBody->loc.p, PTarget->loc.p), reach))
    {
        out.hold         = true;
        out.chosen.state = sp::StateEnemyOnIt;
        PBody->SetLocalVar("SQUAD_POS_STATE", sp::StateEnemyOnIt);
        return out;
    }

    out.chosen = ChosenSpot(PMaster, PBody, PTarget, melee, radius);

    // (2026-12-09, soak U: a mate ran a 40 yalm loop to its arc spot and back) a detour hold runs: its usual place meanwhile
    if (const uint32 detour = PBody->GetLocalVar("SQUAD_POS_DETOUR"); out.chosen.spot.has_value() && detour != 0 && nowSec - detour < DetourHoldSec)
    {
        out.chosen.spot.reset();
        out.chosen.state = sp::StateDetour;
        out.chosen.arc   = 0;
    }

    PBody->SetLocalVar("SQUAD_POS_STATE", static_cast<uint32>(out.chosen.state));
    if (out.chosen.spot.has_value() && out.chosen.state != sp::StateWithYou)
    {
        PBody->SetLocalVar("SQUAD_POS_ARC", out.chosen.arc);
    }

    return out;
}

} // namespace squad::spacing
