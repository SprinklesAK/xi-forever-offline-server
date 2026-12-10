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

#include "gambits_host.h"

#include "gambits_container.h"

#include "ability.h"
#include "ai/ai_container.h"
#include "ai/controllers/gambit_char_controller.h"
#include "ai/controllers/trust_controller.h"
#include "ai/helpers/pathfind.h"
#include "entities/char_entity.h"
#include "entities/trust_entity.h"
#include "recast_container.h"
#include "utils/battleutils.h"

namespace gambits
{

namespace
{

// The host of a trust or squad mate. Every method is the expression the engine used before the host existed, so a
// squad mate's gambits behave exactly as they did.
class TrustHost final : public IGambitsHost
{
public:
    explicit TrustHost(CTrustEntity* PTrust)
    : m_PTrust(PTrust)
    {
    }

    auto Cast(const EntityId target, const SpellID spellid) -> bool override
    {
        const bool ok = Controller()->Cast(target, spellid);
        Trace(m_PTrust, "ma", static_cast<uint32>(spellid), target, ok);
        return ok;
    }

    auto Ability(const EntityId target, const uint16 abilityid) -> bool override
    {
        const bool ok = Controller()->Ability(target, abilityid);
        Trace(m_PTrust, "ja", abilityid, target, ok);
        return ok;
    }

    auto RangedAttack(const EntityId target) -> bool override
    {
        const bool ok = Controller()->RangedAttack(target);
        Trace(m_PTrust, "ra", 0, target, ok);
        return ok;
    }

    auto WeaponSkill(const EntityId target, const uint16 wsid) -> bool override
    {
        const bool ok = Controller()->WeaponSkill(target, wsid);
        Trace(m_PTrust, "ws", wsid, target, ok);
        return ok;
    }

    auto MobSkill(const EntityId target, const uint16 skillid, const std::optional<timer::duration> castTime) -> bool override
    {
        const bool ok = Controller()->MobSkill(target, skillid, castTime);
        Trace(m_PTrust, "ms", skillid, target, ok);
        return ok;
    }

    auto GetTopEnmity() const -> CBattleEntity* override
    {
        return Controller()->GetTopEnmity();
    }

    auto GetPartyPosition() const -> uint8 override
    {
        return Controller()->GetPartyPosition();
    }

    auto ScriptHolds(const uint32 bit) -> bool override
    {
        return Controller()->ScriptHolds(bit);
    }

    auto Master() const -> CCharEntity* override
    {
        return static_cast<CCharEntity*>(m_PTrust->PMaster);
    }

    auto Spells() -> CMobSpellContainer* override
    {
        return m_PTrust->SpellContainer;
    }

    // (2026-12-09, audit bug 5) the same test as IsAbilityOnRecast, as for a character: a squad mate's shared recast group
    // and charges count here too (before, only the ability's own id: Quick Draw, Stratagems, Ready ... looked ready)
    auto HasAbilityRecast(const uint16 abilityId) const -> bool override
    {
        CAbility* PAbility = ability::GetAbility(abilityId);
        if (PAbility == nullptr)
        {
            return m_PTrust->PRecastContainer->HasRecast(xi::RecastType::Ability, static_cast<xi::Recast>(abilityId), 0s);
        }

        return m_PTrust->IsAbilityOnRecast(PAbility);
    }

    auto IsAbilityOnRecast(CAbility* PAbility) const -> bool override
    {
        return m_PTrust->IsAbilityOnRecast(PAbility);
    }

    auto IsFollowingPath() const -> bool override
    {
        return m_PTrust->PAI->PathFind->IsFollowingPath();
    }

    auto SquadRules() const -> bool override
    {
        return battleutils::PlaysBySquadRules(m_PTrust); // (a squad mate; the one companion test, 2026-12-09)
    }

    auto OutOfPlace() const -> bool override
    {
        return Controller()->IsOutOfPlace();
    }

    auto CampCentre() const -> std::optional<position_t> override
    {
        if (m_PTrust->GetLocalVar("SQUAD_ID") == 0)
        {
            return std::nullopt; // (other trusts never hold a camp)
        }

        return CampCentreOf(m_PTrust);
    }

    auto Resting() const -> bool override
    {
        return m_PTrust->GetLocalVar("SQUAD_ID") != 0 && m_PTrust->GetLocalVar("SQUAD_REST_FIGHT_ON") != 0;
    }

    // (2026-12-09, unification phase 5a) a party chat request: the controller's own cast and ability, as before
    auto RequestCast(const EntityId target, const SpellID spellid) -> bool override
    {
        return Cast(target, spellid);
    }

    auto RequestAbility(const EntityId target, const uint16 abilityid) -> bool override
    {
        return Ability(target, abilityid);
    }

    auto ReadyForRequest() const -> bool override
    {
        return true; // (what holds a squad mate is its AI state: squad.cpp trySquadCast reads it)
    }

    auto StartApproach(const EntityId target, const SpellID spellid) -> bool override
    {
        return Controller()->StartApproach(target, spellid);
    }

    auto Approaching() const -> bool override
    {
        return Controller()->IsApproaching();
    }

    auto SteppingIn() const -> bool override
    {
        return Controller()->IsSteppingIn();
    }

private:
    // (looked up on each call, as the engine did: the container is made inside the controller's constructor)
    auto Controller() const -> CTrustController*
    {
        return static_cast<CTrustController*>(m_PTrust->PAI->GetController());
    }

    CTrustEntity* m_PTrust;
};

} // namespace

void Trace(const CBattleEntity* POwner, const char* kind, const uint32 id, const EntityId target, const bool ok)
{
    if (POwner == nullptr || POwner->GetLocalVar("GAMBIT_TRACE") == 0)
    {
        return;
    }

    const auto* PTarget = target.resolve();
    const auto  name    = [&]() -> std::string
    {
        if (PTarget == nullptr)
        {
            return "-";
        }

        return PTarget->getName();
    }();
    const auto* result = [&]
    {
        if (ok)
        {
            return "ok";
        }

        return "refused";
    }();
    ShowInfo(fmt::format("[gambit] {} {} {} -> {} {}", POwner->getName(), kind, id, name, result));
}

void TraceRefusal(const CBattleEntity* POwner, const char* kind, const uint32 id, const EntityId target, const char* why)
{
    if (POwner == nullptr || POwner->GetLocalVar("GAMBIT_TRACE") < 2)
    {
        return;
    }

    const auto* PTarget = target.resolve();
    const auto  name    = [&]() -> std::string
    {
        if (PTarget == nullptr)
        {
            return "-";
        }

        return PTarget->getName();
    }();
    ShowInfo(fmt::format("[gambit] {} {} {} -> {} skipped: {}", POwner->getName(), kind, id, name, why));
}

auto CampCentreOf(const CBaseEntity* PMember) -> std::optional<position_t>
{
    if (PMember == nullptr || PMember->GetLocalVar("SQUAD_CAMP") == 0)
    {
        return std::nullopt;
    }

    const auto decode = [](const uint32 value)
    {
        return static_cast<float>(static_cast<int64>(value) - 10000000) / 100.0f;
    };

    position_t camp = PMember->loc.p;
    camp.x          = decode(PMember->GetLocalVar("SQUAD_CAMP_X"));
    camp.y          = decode(PMember->GetLocalVar("SQUAD_CAMP_Y"));
    camp.z          = decode(PMember->GetLocalVar("SQUAD_CAMP_Z"));
    return camp;
}

auto MakeTrustHost(CTrustEntity* PTrust) -> std::unique_ptr<IGambitsHost>
{
    return std::make_unique<TrustHost>(PTrust);
}

auto ContainerOf(CBaseEntity* PEntity) -> CGambitsContainer*
{
    if (PEntity == nullptr || PEntity->PAI == nullptr)
    {
        return nullptr;
    }

    if (PEntity->objtype == TYPE_TRUST)
    {
        auto* PController = dynamic_cast<CTrustController*>(PEntity->PAI->GetController());
        if (PController == nullptr)
        {
            return nullptr;
        }

        return PController->m_GambitsContainer.get();
    }

    if (PEntity->objtype == TYPE_PC)
    {
        auto* PController = dynamic_cast<CGambitCharController*>(PEntity->PAI->GetController());
        if (PController == nullptr)
        {
            return nullptr;
        }

        return PController->Gambits();
    }

    return nullptr;
}

auto RequestHostOf(CBattleEntity* PMember) -> IGambitsHost*
{
    if (PMember == nullptr || !battleutils::PlaysBySquadRules(PMember))
    {
        return nullptr;
    }

    auto* PContainer = ContainerOf(PMember);
    if (PContainer == nullptr)
    {
        return nullptr;
    }

    return PContainer->Host();
}

} // namespace gambits
