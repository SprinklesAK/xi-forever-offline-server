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

#include "squad_threat.h"

#include "enmity_container.h"
#include "entities/char_entity.h"
#include "entities/mob_entity.h"
#include "entities/trust_entity.h"

#include <algorithm>

namespace squad::threat
{

// FFXI Offline squad (B1, 2026-11-25): the monsters fighting PMaster's party (the player, his party, the mates) within `radius`
// of `anchor`, nearest first. The rule is squad_threat.h; the monsters looked at are the ones the player can see (his spawn
// lists), which covers a camp he stands at and every fight a rule can reach.
auto PartyFoes(CCharEntity* PMaster, const position_t& anchor, const float radius) -> std::vector<CBattleEntity*>
{
    std::vector<CBattleEntity*> out;
    if (PMaster == nullptr)
    {
        return out;
    }

    std::vector<uint32> members;
    // (2026-12-04, Discord Quaiton: "fights on does not work when pets are fighting links") the party's pets count too: yours,
    // a party member's, and the squad's wyverns, avatars and beasts. A link that only fought a pet was nobody's fight.
    const auto addWithPet = [&](const CBattleEntity* PMember)
    {
        members.push_back(PMember->id);
        if (PMember->PPet != nullptr)
        {
            members.push_back(PMember->PPet->id);
        }
    };
    addWithPet(PMaster);
    // clang-format off
    PMaster->ForPartyWithTrusts([&](const CBattleEntity* PMember)
    {
        addWithPet(PMember);
    });
    // clang-format on
    for (const auto* PTrust : PMaster->PTrusts)
    {
        if (PTrust != nullptr)
        {
            addWithPet(PTrust);
        }
    }

    const auto isMember = [&](const uint32 id)
    {
        return std::find(members.begin(), members.end(), id) != members.end();
    };

    std::vector<std::pair<float, CBattleEntity*>> found;
    const auto consider = [&](CBaseEntity* PBase)
    {
        auto* PMob = dynamic_cast<CMobEntity*>(PBase);
        if (PMob == nullptr || PMob->PEnmityContainer == nullptr)
        {
            return;
        }

        Foe foe;
        foe.alive     = !PMob->isDead() && PMob->status != xi::Status::Disappear;
        foe.hostile   = PMob->allegiance == xi::Allegiance::Mob;
        foe.distance  = distance(PMob->loc.p, anchor);
        foe.heightGap = PMob->loc.p.y - anchor.y;
        if (const auto* PTarget = PMob->GetBattleTarget(); PTarget != nullptr)
        {
            foe.targetsParty = isMember(PTarget->id);
        }

        if (!foe.targetsParty)
        {
            for (const auto& [id, entry] : *PMob->PEnmityContainer->GetEnmityList())
            {
                if (entry.active && (entry.CE + entry.VE) > 0 && isMember(id))
                {
                    foe.partyEnmity = true;
                    break;
                }
            }
        }

        if (IsPartyFoe(foe, radius))
        {
            found.emplace_back(foe.distance, PMob);
        }
    };

    for (const auto& [id, PEntity] : PMaster->SpawnMOBList)
    {
        consider(PEntity);
    }

    for (const auto& [id, PEntity] : PMaster->SpawnPETList) // (a monster's pet: allegiance Mob; the players' pets are not)
    {
        consider(PEntity);
    }

    std::sort(found.begin(), found.end(), [](const auto& a, const auto& b)
              {
                  return a.first < b.first;
              });
    for (const auto& [d, PFoe] : found)
    {
        out.push_back(PFoe);
    }

    return out;
}

} // namespace squad::threat
