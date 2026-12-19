#include "ps2float.h"
#include <algorithm>

#pragma STDC FENV_ACCESS ON

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef  int32_t s32;

/// ps2add without using fp adder and relying on setting ftz, daz, and round towards zero
u32 ps2add(u32 a, u32 b) {
	static constexpr u32 SIGN = 0x80000000;
	if ((a & 0x7fffffff) < (b & 0x7fffffff))
		std::swap(a, b); // Make a the larger of the two
	u8 aexp = exponent(a);
	u8 bexp = exponent(b);
	if (!bexp)
		return aexp ? a : a & b & SIGN;
	if (a == (b ^ SIGN))
		return 0;
	u8 shift = aexp - bexp;
	u32 amant = mantissa(a) << 1;
	u32 bmant = mantissa(b) << 1;
	if (shift > 24)
		bmant = 0;
	else
		bmant >>= shift;
	s32 negate = static_cast<s32>(a ^ b) >> 31;
	bmant ^= negate;
	bmant -= negate; // Conditionally negate b if it's the opposite sign of a
	amant += bmant;
	u32 lz = __builtin_clz(amant);
	amant <<= lz;
	amant >>= 31 - 23;
	s32 cexp = aexp + (7 - lz);
	if (cexp > 255)
		return a | 0x7fffffff;
	return (a & SIGN) | (std::max(cexp, 0) << 23) | (amant & 0x7fffff);
}
