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

#include "ai/ai_container.h"
#include "common/earth_time.h"
#include "entities/battle_entity.h"
#include "entities/char_entity.h"
#include "entities/trust_entity.h"
#include "gambits_host.h"
#include "gambits_reach.h"
#include "spell.h"
#include "squad_cast_approach.h"
#include "utils/battleutils.h"

#include <ctime>

namespace gambits::stepin
{

auto IsAreaSelfSpell(const CSpell* PSpell, const CBattleEntity* PTarget, const CBattleEntity* PCaster) -> bool
{
    if (PSpell == nullptr || PTarget != PCaster)
    {
        return false;
    }

    return PSpell->getAOE() == SPELLAOE_RADIAL && PSpell->getSpellGroup() != SPELLGROUP_SONG && PSpell->getRadius() >= 5.0f &&
           (PSpell->getValidTarget() & xi::TargetType::Enemy) == xi::TargetType::None;
}

auto WaitFor(const bool fighting) -> timer::duration
{
    if (fighting)
    {
        return 4s;
    }

    return 7s;
}

auto Covers(const CBattleEntity* PCaster, CCharEntity* PLeader, const float radius) -> bool
{
    if (distance(PCaster->loc.p, PLeader->loc.p) > radius - 1.5f)
    {
        return false;
    }

    if (PLeader->PAI->IsEngaged())
    {
        return true; // in a fight nobody is called off the monster for it
    }

    // (2026-12-09, unification phase 4b) the leader's party: a squad mate waited only for the other squad mates, a bot for
    // everyone. Now both wait for the members that play by the squad's rules (squad mates, bots the engine runs) and the
    // characters (the player, other players, bots); never for a retail trust, which does not close up for it
    bool covered = true;
    // clang-format off
    PLeader->ForPartyWithTrusts([&](const CBattleEntity* PMember)
    {
        if (PMember == nullptr || PMember == PCaster || PMember == PLeader ||
            (PMember->objtype != TYPE_PC && !battleutils::PlaysBySquadRules(PMember)) || PMember->isDead() || PMember->PAI->IsEngaged() ||
            PMember->GetLocalVar("SQUAD_PULL_PHASE") != 0 || PMember->getZone() != PLeader->getZone() ||
            distance(PMember->loc.p, PLeader->loc.p) > MemberNear)
        {
            return; // (out pulling, fighting, or left behind: not waited for)
        }

        if (distance(PCaster->loc.p, PMember->loc.p) > radius - 1.0f)
        {
            covered = false;
        }
    });
    // clang-format on
    return covered;
}

void Gather(CBattleEntity* PLeader, const int seconds)
{
    PLeader->SetLocalVar("SQUAD_GATHER", static_cast<uint32>(earth_time::timestamp() + seconds));
}

void Report(CBattleEntity* POwner, const SpellID spellid, const squad::castapproach::State state, const squad::castapproach::Why why)
{
    POwner->SetLocalVar(squad::castapproach::VarSpell, static_cast<uint32>(spellid));
    POwner->SetLocalVar(squad::castapproach::VarState, static_cast<uint8>(state));
    POwner->SetLocalVar(squad::castapproach::VarWhy, static_cast<uint8>(why));
}

auto Walker::Radius(const CBattleEntity* POwner, const CCharEntity* PLeader, const CSpell* PSpell, const CBattleEntity* PTarget) -> float
{
    if (PSpell == nullptr || POwner == nullptr || PLeader == nullptr || PLeader == POwner || !battleutils::PlaysBySquadRules(POwner))
    {
        return 0.0f;
    }

    if (!IsAreaSelfSpell(PSpell, PTarget, POwner))
    {
        return 0.0f;
    }

    // a member holding a camp does not leave its spot (a squad mate, and since phase 4b a bot at the camp too)
    if (CampCentreOf(POwner).has_value())
    {
        return 0.0f;
    }

    if (PLeader->isDead() || PLeader->getZone() != POwner->getZone() || distance(POwner->loc.p, PLeader->loc.p) > LeaderFar)
    {
        return 0.0f;
    }

    // XI: Forever Offline (2026-12-05, Discord Art-Machine: "mages set to FAR keep coming to melee range for like 5 spells") never
    // in a fight: in a fight the spell covers 20 yalms from where the caster stands (CBattleEntity::OnCastFinished), so it is cast
    // from its spot. Out of a fight the gather stays, measured with that same radius.
    if (PLeader->PAI->IsEngaged() || POwner->PAI->IsEngaged())
    {
        return 0.0f;
    }

    return reach::SquadAreaSpellRadius(true, true, false, false, static_cast<uint16_t>(PSpell->getValidTarget()), PSpell->getRadius());
}

auto Walker::Hold(CBattleEntity* POwner, CCharEntity* PLeader, const CSpell* PSpell, const CBattleEntity* PTarget, const SpellID spellid,
                  const timer::time_point now) -> bool
{
    if (m_Casting)
    {
        return false; // (Tick casts the spell it waited for)
    }

    const float radius = Radius(POwner, PLeader, PSpell, PTarget);
    if (radius <= 0.0f)
    {
        if (m_Spell == spellid)
        {
            Clear(POwner);
        }

        return false; // (another spell, or no step-in now: a step-in under way goes on, Tick decides)
    }

    if (Covers(POwner, PLeader, radius) || (m_Spell != SpellID::None && now - m_Since > WaitFor(false)))
    {
        Clear(POwner);
        return false;
    }

    // (2026-12-09) the newest one asked for is cast at the end (a chat request replaces a rule's), but the wait is not restarted:
    // Protectra and Shellra asking in turn kept a squad mate waiting past WaitFor
    if (m_Spell == SpellID::None)
    {
        m_Since = now;
    }

    m_Spell = spellid;
    POwner->SetLocalVar("GAMBIT_STEPIN", static_cast<uint32>(m_Spell));
    POwner->SetLocalVar("GAMBIT_STEPIN_AT", static_cast<uint32>(std::time(nullptr)));
    Gather(PLeader, GatherOnHold);
    return true;
}

auto Walker::Tick(CBattleEntity* POwner, CCharEntity* PLeader, const timer::time_point now, const Moves& moves) -> bool
{
    namespace ca = squad::castapproach;
    if (m_Spell == SpellID::None)
    {
        return false;
    }

    const SpellID spellid  = m_Spell;
    const float   radius   = Radius(POwner, PLeader, spell::GetSpell(spellid), POwner);
    const bool    fighting = POwner->PAI->IsEngaged() || (PLeader != nullptr && PLeader->PAI->IsEngaged());
    // (2026-12-05) a fight began while it walked in: Radius is 0 in a fight, and the spell is cast from where it stands
    const bool fightBegan = radius <= 0.0f && fighting;
    if ((radius <= 0.0f && !fightBegan) || POwner->isDead())
    {
        Clear(POwner);
        Report(POwner, spellid, ca::State::Failed, ca::Why::Target);
        return false;
    }

    const auto wait = WaitFor(fighting);
    if (fightBegan || Covers(POwner, PLeader, radius) || now - m_Since > wait)
    {
        if (!moves.ready())
        {
            if (now - m_Since > wait + 5s)
            {
                Clear(POwner); // (it never got the chance: the rule asks again)
                Report(POwner, spellid, ca::State::Failed, ca::Why::Busy);
            }

            return true;
        }

        Clear(POwner);
        moves.stand();
        m_Casting = true;
        // (B11, 2026-11-27) the outcome is kept for a chat request that is waiting on it (it was dropped: an "On it" with no cast)
        const bool started = moves.cast(spellid);
        m_Casting          = false;
        const auto state   = [&]
        {
            if (started)
            {
                return ca::State::Cast;
            }

            return ca::State::Failed;
        }();
        const auto why = [&]
        {
            if (started)
            {
                return ca::Why::None;
            }

            return ca::Why::Busy;
        }();
        Report(POwner, spellid, state, why);
        return true;
    }

    Gather(PLeader, GatherOnWalk);
    POwner->SetLocalVar("GAMBIT_STEPIN_AT", static_cast<uint32>(std::time(nullptr)));
    moves.walkIn(PLeader);
    return true;
}

auto Walker::Waiting() const -> bool
{
    return m_Spell != SpellID::None;
}

void Walker::Clear(CBattleEntity* POwner)
{
    if (m_Spell != SpellID::None)
    {
        m_Spell = SpellID::None;
        POwner->SetLocalVar("GAMBIT_STEPIN", 0);
    }
}

auto Approach::Start(CBattleEntity* POwner, const EntityId& target, const SpellID spellid, const timer::time_point now) -> bool
{
    if (m_Spell != SpellID::None)
    {
        return false;
    }

    m_Spell  = spellid;
    m_Target = target;
    m_Since  = now;
    Report(POwner, spellid, squad::castapproach::State::Waiting, squad::castapproach::Why::None);
    return true;
}

auto Approach::Tick(CBattleEntity* POwner, const CCharEntity* PLeader, const timer::time_point now, const ApproachMoves& moves) -> bool
{
    namespace ca = squad::castapproach;
    if (m_Spell == SpellID::None)
    {
        return false;
    }

    const SpellID spellid = m_Spell;
    CSpell*       PSpell  = spell::GetSpell(spellid);
    auto*         PTarget = m_Target.resolve<CBattleEntity>();
    const bool    forDead = PSpell != nullptr && (PSpell->getValidTarget() & xi::TargetType::PlayerDead) != xi::TargetType::None;

    ca::StepFacts facts;
    facts.targetOk   = PSpell != nullptr && PTarget != nullptr && !POwner->isDead() && PTarget->getZone() == POwner->getZone() &&
                     PTarget->isDead() == forDead;
    facts.fighting   = POwner->PAI->IsEngaged() || (PLeader != nullptr && PLeader->PAI->IsEngaged());
    facts.spellReady = facts.targetOk && moves.ready(spellid);
    facts.canMove    = POwner->GetSpeed() > 0 && moves.canMove();
    facts.elapsedSec = static_cast<int>(std::chrono::duration_cast<std::chrono::seconds>(now - m_Since).count());
    if (facts.targetOk)
    {
        facts.dist = distance(POwner->loc.p, PTarget->loc.p);
        // (2026-12-05) the squad range the cast is checked with (gambits_reach.h SquadSpellRange), so it walks no further than needed
        facts.reach = ca::Reach(reach::SquadSpellRange(PSpell->getRange()), PTarget->modelHitboxSize, POwner->modelHitboxSize);
    }

    const auto next = ca::Next(facts);
    if (next.step == ca::Step::Walk)
    {
        moves.walkTo(PTarget, std::max(1.0f, facts.reach - 2.0f));
        return true;
    }

    m_Spell = SpellID::None;
    m_Target.clean();
    moves.stand();
    if (next.step == ca::Step::Cast)
    {
        const bool started = moves.cast(PTarget->entityId(), spellid);
        const auto state   = [&]
        {
            if (started)
            {
                return ca::State::Cast;
            }

            return ca::State::Failed;
        }();
        const auto why = [&]
        {
            if (started)
            {
                return ca::Why::None;
            }

            return ca::Why::Busy;
        }();
        Report(POwner, spellid, state, why);
        return started;
    }

    Report(POwner, spellid, ca::State::Failed, next.why);
    return false;
}

auto Approach::Waiting() const -> bool
{
    return m_Spell != SpellID::None;
}

} // namespace gambits::stepin
