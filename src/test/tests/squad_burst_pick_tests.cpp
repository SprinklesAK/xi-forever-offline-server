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

// XI: Forever Offline: which spell "Magic burst" prefers, now that elemental Ninjutsu bursts too
// (map/ai/helpers/squad_burst_pick.h).

#include "map/ai/helpers/squad_burst_pick.h"

#include <catch2/catch_test_macros.hpp>

using squad::burst::Better;
using squad::burst::Candidate;
using squad::burst::FirstInBurst;

TEST_CASE("burst pick: elemental magic before Ninjutsu at the same resistance", "[squad][burst]")
{
    constexpr Candidate fire3{ 0, 1, 146, 3000 }; // Fire III
    constexpr Candidate katon{ 0, 0, 320, 1000 }; // Katon: Ichi (higher id, faster)
    static_assert(Better(fire3, katon));
    static_assert(!Better(katon, fire3));
    CHECK(Better(fire3, katon));
}

TEST_CASE("burst pick: the lower resistance first, even for Ninjutsu", "[squad][burst]")
{
    constexpr Candidate fireResisted{ 2, 1, 146, 3000 };
    constexpr Candidate raiton{ 0, 0, 329, 1000 }; // the other element of the window, resisted less
    CHECK(Better(raiton, fireResisted));
}

TEST_CASE("burst pick: within Ninjutsu the higher tier, then the faster cast", "[squad][burst]")
{
    constexpr Candidate ichi{ 0, 0, 320, 1000 };
    constexpr Candidate ni{ 0, 0, 321, 1500 };
    CHECK(Better(ni, ichi)); // Katon: Ni over Ichi
    CHECK(Better(Candidate{ 0, 0, 321, 1000 }, ni)); // same spell, faster
    CHECK_FALSE(Better(ni, ni));
}

TEST_CASE("burst pick: Banish, Holy and Drain only when no nuke fits", "[squad][burst]")
{
    // (2026-12-10, Discord Drekster) Fusion: the monster resists fire more than light, still Fire III over Banish II
    constexpr Candidate fire3{ 2, 1, 146, 2000, true };
    constexpr Candidate banish2{ -1, 1, 29, 1500, false };
    static_assert(Better(fire3, banish2));
    CHECK(Better(fire3, banish2));
    CHECK_FALSE(Better(banish2, fire3));
    // with no nuke, the better of the others as before
    constexpr Candidate banish{ -1, 1, 28, 1000, false };
    CHECK(Better(banish2, banish));
}

TEST_CASE("burst pick: a main White Mage takes Banish / Holy first", "[squad][burst]")
{
    using squad::burst::BurstMain;
    // WHM/BLM: its own Banish before the sub's Fire, Drain never first
    static_assert(FirstInBurst(BurstMain::WhiteMage, true, false, false));
    static_assert(!FirstInBurst(BurstMain::WhiteMage, false, false, false));
    static_assert(!FirstInBurst(BurstMain::WhiteMage, false, true, false));
    // BLM/WHM and everyone else: the real nukes first (Ninjutsu included)
    static_assert(FirstInBurst(BurstMain::Other, false, false, false));
    static_assert(FirstInBurst(BurstMain::Other, false, false, true));
    static_assert(!FirstInBurst(BurstMain::Other, true, false, false));
    static_assert(!FirstInBurst(BurstMain::Other, false, true, false));
    constexpr Candidate banish2{ 0, 1, 29, 1500, FirstInBurst(BurstMain::WhiteMage, true, false, false) };
    constexpr Candidate fire{ -1, 1, 144, 1000, FirstInBurst(BurstMain::WhiteMage, false, false, false) };
    CHECK(Better(banish2, fire)); // even at a worse resistance
    CHECK(!Better(fire, banish2));
}

TEST_CASE("burst pick: a main Ninja takes its elemental Ninjutsu first", "[squad][burst]")
{
    using squad::burst::BurstMain;
    // NIN/BLM: Katon before the sub's Fire, and before Thunder of the same window even when that is resisted less
    static_assert(FirstInBurst(BurstMain::Ninja, false, false, true));
    static_assert(!FirstInBurst(BurstMain::Ninja, false, false, false));
    static_assert(!FirstInBurst(BurstMain::Ninja, false, true, false));
    constexpr Candidate katon{ 0, 0, 320, 1000, FirstInBurst(BurstMain::Ninja, false, false, true) };
    constexpr Candidate fire2{ 0, 1, 145, 1500, FirstInBurst(BurstMain::Ninja, false, false, false) };
    constexpr Candidate thunder{ -1, 1, 164, 1500, FirstInBurst(BurstMain::Ninja, false, false, false) };
    CHECK(Better(katon, fire2));
    CHECK(Better(katon, thunder));
    CHECK(!Better(fire2, katon));
    // RDM/NIN (not a main Ninja) keeps its elemental magic first, as before
    constexpr Candidate katonRdm{ 0, 0, 320, 1000, FirstInBurst(BurstMain::Other, false, false, true) };
    constexpr Candidate fire3Rdm{ 0, 1, 146, 3000, FirstInBurst(BurstMain::Other, false, false, false) };
    CHECK(Better(fire3Rdm, katonRdm));
}