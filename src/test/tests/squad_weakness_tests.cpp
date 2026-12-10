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

// XI: Forever Offline (2026-12-10): the conditions WEAK_TO / RESISTS_TO and UNDER_TWO_HOUR (map/ai/helpers/squad_weakness.h).

#include "map/ai/helpers/squad_weakness.h"

#include <algorithm>
#include <catch2/catch_test_macros.hpp>

using namespace squad::weakness;

TEST_CASE("weakness: takes more / less damage", "[squad][weakness]")
{
    static_assert(IsWeak(2500, 0));   // a skeleton to blunt: +25 %
    static_assert(!Resists(2500, 0));
    static_assert(Resists(-5000, 0)); // takes half
    static_assert(!IsWeak(-5000, 0));
    CHECK_FALSE(IsWeak(0, 0)); // no data: neither
    CHECK_FALSE(Resists(0, 0));
}

TEST_CASE("weakness: an element's resistance rank when there is no damage mod", "[squad][weakness]")
{
    CHECK(IsWeak(0, -1));
    CHECK(Resists(0, 2));
    CHECK_FALSE(IsWeak(-1000, -1)); // the damage mod wins
}

TEST_CASE("weakness: the 2-hour effects", "[squad][weakness]")
{
    const auto has = [](uint16_t id) { return std::ranges::find(TwoHourEffects, id) != TwoHourEffects.end(); };
    CHECK(has(48));       // Chainspell
    CHECK(has(44));       // Mighty Strikes
    CHECK(has(55));       // Astral Flow
    CHECK_FALSE(has(45)); // Boost
    CHECK(static_cast<uint16_t>(Type::Dark) == 13);
}

TEST_CASE("weakness: one 2-hour or any", "[squad][weakness]")
{
    CHECK(TwoHourWanted(0, 48));   // ANY: Chainspell counts
    CHECK(TwoHourWanted(0, 44));   // ANY: Mighty Strikes counts
    CHECK(TwoHourWanted(48, 48));  // CHAINSPELL: Chainspell counts
    CHECK(!TwoHourWanted(48, 44)); // CHAINSPELL: Mighty Strikes does not
}
