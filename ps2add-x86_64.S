#ifdef __x86_64__

.intel_syntax noprefix
.text
#ifdef __APPLE__
#define GNAME(x) _##x
#else
#define GNAME(x) x
#endif

// If enabled, optimizes ASM for use with SSE rounding mode set to RTZ
#define USE_RTZ 0

.balign 16
.globl GNAME(ps2add_asm)
GNAME(ps2add_asm):
	mov    eax, edi
	mov    edx, esi
	and    eax, 0x7fffffff // eax = a & 0x7fffffff
	and    edx, 0x7fffffff // edx = b & 0x7fffffff
	mov    ecx, edi
	cmp    eax, edx         // if (eax < edx)
	cmovb  edi, esi         //   swap esi, edi
	cmovb  esi, ecx
	mov    ecx, edi
	shr    ecx, 23          // ecx = a >> 23
	mov    eax, esi
	shr    eax, 23          // eax = b >> 23
	test   al, al
	jz     Lps2add_asm_add_zero
	mov    r9d, ecx         // r9d = a >> 23
	sub    ecx, eax         // cl = shift = (a >> 23) - (b >> 23)
	mov    eax, 0x7fffff
	mov    edx, esi
	and    edx, eax
	or     edx, 0x800000
	add    edx, edx         // edx = bmant = ((b & 0x7fffff) | 0x800000) << 1
	sar    edx, cl          // bmant >>= shift
	xor    r10d, r10d
	cmp    cl, 25
	cmovae edx, r10d        // if (shift > 24) bmant = 0
	xor    esi, edi
	cmp    esi, 0x80000000
	jz     Lps2add_asm_full_cancel
	sar    esi, 31          // eax = negate = static_cast<s32>(a ^ b) >> 31
	xor    edx, esi
	sub    edx, esi         // if (negate) edx = -edx
	and    eax, edi
	or     eax, 0x800000
	add    eax, eax         // eax = amant = ((a & 0x7fffff) | 0x800000) << 1
	add    eax, edx         // amant += bmant
	bsr    edx, eax
	mov    ecx, edx
	xor    ecx, 31          // ecx = clz(amant)
	shl    eax, cl          // amant <<= clz(amant)
	shr    eax, 8           // amant >>= 31 - 23
	and    eax, 0x7fffff    // eax = amant & 0x7fffff
	sub    edx, 24          // edx = 7 - clz(amant)
	xor    esi, esi
	movzx  ecx, r9b         // ecx = aexp = ((a >> 23) & 0xff)
	add    ecx, edx         // ecx = cexp = aexp + (7 - clz(amant))
	cmovs  ecx, esi         // if (underflow) cexp = 0
	cmp    ecx, 256
	jae    Lps2add_asm_overflow
	and    edi, 0x80000000
	or     eax, edi
	shl    ecx, 23
	or     eax, ecx
	ret

Lps2add_asm_add_zero:
	mov    eax, edi
	and    eax, 0x80000000
	and    eax, esi
	test   cl, cl
	cmovnz eax, edi
	ret

Lps2add_asm_full_cancel:
	xor eax, eax
	ret

Lps2add_asm_overflow:
	mov eax, edi
	or  eax, 0x7fffffff
	ret

.balign 16
.globl GNAME(ps2add_avx)
GNAME(ps2add_avx):
	vbroadcastss xmm9, [rip + mask_sign]     // xmm9 = 0x80000000
	vpxor        xmm2, xmm0, xmm1            // xmm2 = a ^ b
	vpandn       xmm5, xmm9, xmm0            // xmm5 = a & 0x7fffffff
	vpandn       xmm3, xmm9, xmm1            // xmm3 = b & 0x7fffffff
	vpand        xmm2, xmm9, xmm2            // xmm2 = (a ^ b) & 0x80000000
	vpcmpgtd     xmm3, xmm3, xmm5            // xmm3 = (b & 0x7fffffff) > (a & 0x7fffffff)
	vpblendvb    xmm6, xmm0, xmm1, xmm3      // xmm6 = max(a, b)
	vpblendvb    xmm7, xmm1, xmm0, xmm3      // xmm7 = min(a, b)
	vbroadcastss xmm4, [rip + mask_exponent] // xmm4 = 0x7f800000
	vpand        xmm5, xmm4, xmm6            // xmm5 = exponent(a)
	vpand        xmm8, xmm4, xmm7            // xmm8 = exponent(b)
	vpsubd       xmm0, xmm5, xmm8            // xmm0 = shift = exponent(a) - exponent(b)
	vbroadcastss xmm4, [rip + mask_mantissa] // xmm4 = 0x007fffff
	vpand        xmm3, xmm4, xmm7            // xmm3 = b & 0x7fffff
	vpor         xmm3, xmm3, xmm2            // xmm3 = (b & 0x7fffff) | ((a ^ b) & 0x80000000)
	vpand        xmm2, xmm4, xmm6            // xmm2 = a & 0x7fffff
	vbroadcastss xmm1, [rip + const_exp_151] // xmm1 = (24 + 127) << 23
	vpsubd       xmm4, xmm1, xmm0            // xmm4 = ((24 - shift) + 127) << 23
	vpor         xmm3, xmm3, xmm4            // xmm3 = float{sign: sign(a) != sign(b), exp: 25 - shift, mantissa: mantissa(b)}
	vcvttps2dq   xmm3, xmm3                  // xmm3 = bmant
	vbroadcastss xmm4, [rip + const_exp_24]  // xmm4 = 24 << 23
	vpcmpgtd     xmm4, xmm0, xmm4            // xmm4 = shift > 24
	vpandn       xmm3, xmm4, xmm3            // xmm3 = shift > 24 ? 0 : bmant
	vbroadcastss xmm4, [rip + const_exp_1]   // xmm4 = 0x800000
	vpor         xmm4, xmm4, xmm2            // xmm4 = ((a & 0x7fffff) | 0x800000)
	vpaddd       xmm4, xmm4, xmm4            // xmm4 = amant
#if USE_RTZ
	vpaddd       xmm4, xmm4, xmm3            // xmm4 = amant + bmant
	vcvtdq2ps    xmm3, xmm4                  // xmm3 = float(amant + bmant)
#else
	vpaddd       xmm3, xmm4, xmm3            // xmm3 = amant + bmant
	vpsrld       xmm4, xmm3, 24              // xmm4 = (amant + bmant) >> 24
	vpandn       xmm3, xmm4, xmm3            // xmm3 = ensure cvtdq2ps rounds down (amant + bmant)
	vcvtdq2ps    xmm3, xmm3                  // xmm3 = float(amant + bmant)
#endif
	vpsubd       xmm1, xmm5, xmm1            // xmm1 = exponent(a) - 25
	vpaddd       xmm3, xmm3, xmm1            // xmm3 = overflow or underflow ? -something : c & 0x7fffffff
	vpsrad       xmm1, xmm3, 31              // xmm1 = overflow or underflow
	vpslld       xmm1, xmm1, 23              // xmm1 = overflow or underflow ? 0xff800000 : 0
	vpandn       xmm3, xmm1, xmm3            // xmm3 = c & (overflow or underflow ? 0x7fffff : 0x7ffffff)
#if USE_RTZ
	vpsrld       xmm4, xmm4, 25              // xmm4 = (amant + bmant) >> 25
	vpor         xmm4, xmm4, xmm5            // xmm4 = overflow ? 0x7f800001 : something lower
	vbroadcastss xmm1, [rip + mask_exponent] // xmm1 = 0x7f800000
#else
	vpor         xmm4, xmm4, xmm5            // xmm4 = overflow ? 0x7f800002 : something lower
	vbroadcastss xmm1, [rip + overflow_chk]  // xmm1 = 0x7f800001
#endif
	vpcmpgtd     xmm1, xmm4, xmm1            // xmm1 = overflow
	vpandn       xmm1, xmm9, xmm1            // xmm1 = overflow ? 0x7fffffff : 0
	vpxor        xmm2, xmm9, xmm7            // xmm2 = b ^ 0x80000000
	vpcmpeqd     xmm2, xmm2, xmm6            // xmm2 = a == (b ^ 0x80000000)
	vpand        xmm7, xmm9, xmm7            // xmm7 = b & 0x80000000
	vpxor        xmm4, xmm4, xmm4            // xmm4 = 0
	vpcmpgtd     xmm5, xmm5, xmm4            // xmm5 = exponent(a) > 0
	vpor         xmm5, xmm5, xmm7            // xmm5 = exponent(a) > 0 ? 0xffffffff : b & 0x80000000
	vpand        xmm5, xmm5, xmm6            // xmm5 = exponent(a) > 0 ? a : a & b & 0x80000000
	vpcmpeqd     xmm4, xmm8, xmm4            // xmm4 = exponent(b) == 0
	vpor         xmm6, xmm9, xmm4            // xmm6 = exponend(b) == 0 ? 0xffffffff : 0x80000000
	vpor         xmm4, xmm4, xmm2            // xmm4 = andn mask for c
	vpandn       xmm0, xmm4, xmm3            // xmm0 = apply andn mask to c
	vpand        xmm5, xmm5, xmm6            // xmm5 = exponent(b) == 0 ? c : a & 0x80000000
	vpor         xmm5, xmm5, xmm1            // xmm5 = or mask for c
	vpor         xmm0, xmm0, xmm5            // xmm0 = c
	ret

.balign 16
.globl GNAME(ps2add_sse4)
GNAME(ps2add_sse4):
	movdqa    xmm6, xmm0
	movdqa    xmm7, xmm1
	movaps    xmm5, [rip + sse_mask_rest]
	pand      xmm5, xmm0                      // xmm5 = a & 0x7fffffff
	pxor      xmm0, xmm1                      // xmm0 = a ^ b
	movaps    xmm2, [rip + sse_mask_sign]
	pand      xmm2, xmm0                      // xmm2 = (a ^ b) & 0x80000000
	movaps    xmm0, [rip + sse_mask_rest]
	pand      xmm0, xmm1                      // xmm0 = b & 0x7fffffff
	pcmpgtd   xmm0, xmm5                      // xmm0 = (b & 0x7fffffff) > (a & 0x7fffffff)
	pblendvb  xmm7, xmm6, xmm0                // xmm7 = min(a, b)
	pblendvb  xmm6, xmm1, xmm0                // xmm6 = max(a, b)
	movaps    xmm0, [rip + sse_mask_exponent]
	pand      xmm0, xmm6                      // xmm0 = exponent(a)
	movaps    xmm8, [rip + sse_mask_exponent]
	pand      xmm8, xmm7                      // xmm8 = exponent(b)
	movdqa    xmm5, xmm0                      // xmm5 = exponent(a)
	psubd     xmm0, xmm8                      // xmm0 = shift = exponent(a) - exponent(b)
	movaps    xmm3, [rip + sse_mask_mantissa]
	pand      xmm3, xmm7                      // xmm3 = b & 0x7fffff
	por       xmm3, xmm2                      // xmm3 = (b & 0x7fffff) | ((a ^ b) & 0x80000000)
	movaps    xmm2, [rip + sse_mask_mantissa]
	pand      xmm2, xmm6                      // xmm2 = a & 0x7fffff
	movaps    xmm4, [rip + sse_const_exp_151] // xmm4 = (24 + 127) << 23
	psubd     xmm4, xmm0                      // xmm4 = ((24 - shift) + 127) << 23
	por       xmm3, xmm4                      // xmm3 = float{sign: sign(a) != sign(b), exp: 25 - shift, mantissa: mantissa(b)}
	cvttps2dq xmm3, xmm3                      // xmm3 = bmant
	pcmpgtd   xmm0, [rip + sse_const_exp_24]  // xmm0 = shift > 24
	pandn     xmm0, xmm3                      // xmm0 = shift > 24 ? 0 : bmant
	por       xmm2, [rip + sse_const_exp_1]   // xmm2 = ((a & 0x7fffff) | 0x800000)
	paddd     xmm2, xmm2                      // xmm2 = amant
	paddd     xmm2, xmm0                      // xmm2 = amant + bmant
#if USE_RTZ
	cvtdq2ps  xmm3, xmm2                      // xmm3 = float(amant + bmant)
#else
	movdqa    xmm3, xmm2                      // xmm3 = amant + bmant
	psrld     xmm2, 24                        // xmm2 = (amant + bmant) >> 24
	movdqa    xmm1, xmm2                      // xmm1 = (amant + bmant) >> 24
	pandn     xmm2, xmm3                      // xmm2 = ensure cvtdq2ps rounds down (amant + bmant)
	cvtdq2ps  xmm3, xmm2                      // xmm3 = float(amant + bmant)
#endif
	movdqa    xmm0, xmm5                      // xmm0 = exponent(a)
	psubd     xmm0, [rip + sse_const_exp_151] // xmm0 = exponent(a) - 25
	paddd     xmm3, xmm0                      // xmm3 = overflow or underflow ? -something : c & 0x7fffffff
	movdqa    xmm0, xmm3                      // xmm0 = overflow or underflow ? -something : c & 0x7fffffff
	psrad     xmm3, 31                        // xmm3 = overflow or underflow
	pslld     xmm3, 23                        // xmm3 = overflow or underflow ? 0xff800000 : 0
	pandn     xmm3, xmm0                      // xmm3 = c & (overflow or underflow ? 0x7fffff : 0x7ffffff)
#if USE_RTZ
	psrld     xmm2, 25                        // xmm2 = (amant + bmant) >> 25
	por       xmm2, xmm5                      // xmm2 = overflow ? 0x7f800001 : something lower
	pcmpgtd   xmm2, [rip + sse_mask_exponent] // xmm2 = overflow
	pand      xmm2, [rip + sse_mask_rest]     // xmm2 = overflow ? 0x7fffffff : 0
#else
	por       xmm1, xmm5                      // xmm1 = overflow ? 0x7f800002 : something lower
	pcmpgtd   xmm1, [rip + sse_overflow_chk]  // xmm1 = overflow
	pand      xmm1, [rip + sse_mask_rest]     // xmm1 = overflow ? 0x7fffffff : 0
#endif
	movaps    xmm4, [rip + sse_mask_sign]     // xmm4 = 0x80000000
	pxor      xmm4, xmm7                      // xmm4 = b ^ 0x80000000
	pcmpeqd   xmm4, xmm6                      // xmm4 = a == (b ^ 0x80000000)
	pand      xmm7, [rip + sse_mask_sign]     // xmm7 = b & 0x80000000
	pxor      xmm0, xmm0                      // xmm0 = 0
	pcmpgtd   xmm5, xmm0                      // xmm5 = exponent(a) > 0
	por       xmm5, xmm7                      // xmm5 = exponent(a) > 0 ? 0xffffffff : b & 0x80000000
	pand      xmm5, xmm6                      // xmm5 = exponent(a) > 0 ? a : a & b & 0x80000000
	pcmpeqd   xmm0, xmm8                      // xmm0 = exponent(b) == 0
	movdqa    xmm6, xmm0                      // xmm6 = exponent(b) == 0
	por       xmm6, [rip + sse_mask_sign]     // xmm6 = exponend(b) == 0 ? 0xffffffff : 0x80000000
	por       xmm0, xmm4                      // xmm0 = andn mask for c
	pandn     xmm0, xmm3                      // xmm0 = apply andn mask to c
	pand      xmm5, xmm6                      // xmm5 = exponent(b) == 0 ? c : a & 0x80000000
#if USE_RTZ
	por       xmm5, xmm2                      // xmm5 = or mask for c
#else
	por       xmm5, xmm1                      // xmm5 = or mask for c
#endif
	por       xmm0, xmm5                      // xmm0 = c
	ret

.data
.balign 64
sse_mask_sign:
.int 0x80000000, 0x80000000, 0x80000000, 0x80000000
sse_mask_rest:
.int 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7fffffff
sse_mask_exponent:
.int 0x7f800000, 0x7f800000, 0x7f800000, 0x7f800000
sse_const_exp_1:
.int   1 << 23,   1 << 23,   1 << 23,   1 << 23
sse_const_exp_24:
.int  24 << 23,  24 << 23,  24 << 23,  24 << 23
sse_const_exp_151:
.int 151 << 23, 151 << 23, 151 << 23, 151 << 23
sse_mask_mantissa:
.int 0x007fffff, 0x007fffff, 0x007fffff, 0x007fffff
#if !USE_RTZ
sse_overflow_chk:
.int 0x7f800001, 0x7f800001, 0x7f800001, 0x7f800001
#endif

.balign 64
mask_sign:
.int 0x80000000
mask_exponent:
.int 0x7f800000
const_exp_1:
.int 1 << 23
const_exp_24:
.int 24 << 23
const_exp_151:
.int 151 << 23
mask_mantissa:
.int 0x007fffff
#if !USE_RTZ
overflow_chk:
.int 0x7f800001
#endif

#endif // __x86_64__
