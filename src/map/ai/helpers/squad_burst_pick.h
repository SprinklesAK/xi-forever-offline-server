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

#include <cstdint>

// XI: Forever Offline (2026-11-30, magic bursts for more jobs): which of two spells "Magic burst" (BestBurstSpell) prefers.
// Elemental Ninjutsu (Katon ... Suiton) bursts too now; their spell ids are higher than the elemental magic's, so the old
// "higher id wins" would have made a RDM/NIN burst with Katon: Ichi instead of Fire III. Order: the lower resistance rank
// of the target first, then elemental magic before Ninjutsu, then the higher spell id (the higher tier), then the faster cast.
// Free of engine types so it can be unit tested on its own (src/test/tests/squad_burst_pick_tests.cpp).
namespace squad::burst
{

struct Candidate
{
    int32_t  resist;   // the target's resistance rank to the element (lower = better)
    int32_t  kind;     // 1 = elemental magic, 0 = Ninjutsu
    uint16_t spellId;  // a higher id = a higher tier within a family
    int64_t  castMs;   // the estimated cast time
    // (2026-12-10, Discord Drekster "Exclude Banish from the list of spells BLM uses") a real nuke (elemental magic or Ninjutsu);
    // false for Banish, Holy and Drain, which are only used when no nuke of the window fits (before, a lower light resistance
    // made a BLM/WHM burst Fusion with Banish)
    bool nuke = true;
};

// (2026-12-10, Discord FalconX51 / the owner) which spells come first in a burst: for a main White Mage, its own Banish and
// Holy (a WHM/BLM bursts a light chain with Banish, not its sub's Fire); for a main Ninja, its own elemental Ninjutsu (a
// NIN/BLM bursts with Katon, not its sub's Fire, whatever the resistance); for everyone else the real nukes. Drain is never
// first. The result goes into Candidate::nuke ("this one first").
enum class BurstMain
{
    Other,
    WhiteMage,
    Ninja,
};

constexpr auto FirstInBurst(BurstMain main, bool divine, bool drain, bool ninjutsu) -> bool
{
    switch (main)
    {
        case BurstMain::WhiteMage:
            return divine;
        case BurstMain::Ninja:
            return ninjutsu;
        default:
            return !divine && !drain;
    }
}

constexpr auto Better(const Candidate& c, const Candidate& best) -> bool
{
    if (c.nuke != best.nuke)
    {
        return c.nuke;
    }

    if (c.resist != best.resist)
    {
        return c.resist < best.resist;
    }

    if (c.kind != best.kind)
    {
        return c.kind > best.kind;
    }

    if (c.spellId != best.spellId)
    {
        return c.spellId > best.spellId;
    }

    return c.castMs < best.castMs;
}

} // namespace squad::burst
