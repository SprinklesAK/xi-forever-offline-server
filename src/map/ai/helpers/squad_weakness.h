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

#include <array>
#include <cstdint>

// XI: Forever Offline (2026-12-10, Discord arioch / Phenomffxi): the conditions WEAK_TO / RESISTS_TO (a damage type) and
// UNDER_TWO_HOUR (a 2-hour effect). Free of engine types so it can be unit tested on its own (squad_weakness_tests.cpp).
namespace squad::weakness
{

// the condition's argument (squad_rulesets.lua R.WEAKNESS_TYPES numbers them the same)
enum class Type : uint16_t
{
    None     = 0,
    Slashing = 1,
    Piercing = 2,
    Blunt    = 3,
    HandToHand = 4,
    Magic    = 5,
    Fire     = 6, // ... the eight elements in the server's order: Fire, Ice, Wind, Earth, Thunder, Water, Light, Dark
    Dark     = 13,
};

// sdt: the *_SDT mod (or UDMGMAGIC for Magic), in 1/10000 (+2500 = takes 125 %); rank: the elemental resistance rank (0 for
// the physical types and Magic). Weak: takes more (sdt > 0), or a negative resistance rank. Resists: takes less (sdt < 0)
// or a positive rank. Both false when the family has no data (all zeros, the common case).
constexpr auto IsWeak(int32_t sdt, int32_t rank) -> bool
{
    return sdt > 0 || (sdt == 0 && rank < 0);
}

constexpr auto Resists(int32_t sdt, int32_t rank) -> bool
{
    return sdt < 0 || (sdt == 0 && rank > 0);
}

// the effect ids (xi.effect) of the 2-hour abilities that leave one on the user
inline constexpr std::array<uint16_t, 15> TwoHourEffects = { 44, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 126, 163, 166, 376 };

// (2026-12-10, the owner) UNDER_TWO_HOUR's argument: 0 = any 2-hour, else that one effect id (squad_rulesets.lua
// R.TWO_HOUR_TYPES). True when the 2-hour `effect` counts for the rule.
constexpr auto TwoHourWanted(uint32_t arg, uint16_t effect) -> bool
{
    return arg == 0 || arg == effect;
}

} // namespace squad::weakness
