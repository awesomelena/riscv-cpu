#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "softfloat.h"

static uint64_t rs = 88172645463325252ull;
static uint64_t r64(void) { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return rs; }
static unsigned rn(unsigned n) { return (unsigned) (r64() % n); }

// operand generation, per format
typedef struct { int ebits, fbits; } fmt_t;
static const fmt_t FS = {8, 23}, FD = {11, 52};

static uint64_t mk(fmt_t f, uint64_t s, uint64_t e, uint64_t frac)
{
    return (s << (f.ebits + f.fbits)) | ((e & ((1ull << f.ebits) - 1)) << f.fbits)
           | (frac & ((1ull << f.fbits) - 1));
}
static uint64_t fracmask(fmt_t f) { return (1ull << f.fbits) - 1; }
static uint64_t emaxf(fmt_t f) { return (1ull << f.ebits) - 1; }   // all-ones exponent

static uint64_t rand_frac(fmt_t f)
{
    switch (rn(8)) {
    case 0: return 0;
    case 1: return fracmask(f);                                // all ones
    case 2: return 1ull << rn(f.fbits);                        // one bit
    case 3: return fracmask(f) ^ (1ull << rn(f.fbits));        // one zero
    case 4: return r64() & ((1ull << rn(f.fbits + 1)) - 1);    // low bits
    case 5: return (r64() & fracmask(f)) & ~((1ull << rn(f.fbits)) - 1); // high bits
    default: return r64() & fracmask(f);
    }
}

static uint64_t gen(fmt_t f)
{
    uint64_t s = r64() & 1, bias = (1ull << (f.ebits - 1)) - 1, em = emaxf(f);
    switch (rn(20)) {
    case 0: case 1: return r64() & ((f.ebits == 8) ? 0xFFFFFFFFull : ~0ull);
    case 2: {                                                   // special values
        switch (rn(12)) {
        case 0: return mk(f, s, 0, 0);                          // zero
        case 1: return mk(f, s, em, 0);                         // inf
        case 2: return mk(f, s, em, 1ull << (f.fbits - 1));     // qNaN
        case 3: return mk(f, s, em, 1 + (r64() & (fracmask(f) >> 1))); // sNaN
        case 4: return mk(f, s, 0, 1);                          // min subnormal
        case 5: return mk(f, s, 0, fracmask(f));                // max subnormal
        case 6: return mk(f, s, 1, 0);                          // min normal
        case 7: return mk(f, s, em - 1, fracmask(f));           // max finite
        case 8: return mk(f, s, bias, 0);                       // 1.0 
        case 9: return mk(f, s, bias - 1, fracmask(f));         // just below 1
        case 10: return mk(f, s, bias, 1);                      // just above 1
        default: return mk(f, s, em, r64());                    // any NaN
        }
    }
    case 3: case 4: return mk(f, s, 0, rand_frac(f));           // subnormal (or zero)
    case 5: return mk(f, s, em - 1 - rn(8), rand_frac(f));      // near overflow 
    case 6: return mk(f, s, 1 + rn(8), rand_frac(f));           // near underflow
    case 7: return mk(f, s, bias - (f.fbits + 4) + rn(2 * (f.fbits + 4)), rand_frac(f)); // near 1
    case 8: return mk(f, s, (bias >> 1) + rn((unsigned) bias), rand_frac(f)); // products near the bottom
    default: return mk(f, s, 1 + rn((unsigned) em - 1), rand_frac(f));       // any finite norma
    }
}

// SoftFloat calls
static float32_t f32(uint64_t v) { float32_t x; x.v = (uint32_t) v; return x; }
static float64_t f64(uint64_t v) { float64_t x; x.v = v; return x; }

static uint64_t fma_ref(int op, int d, uint64_t a, uint64_t b, uint64_t c)
{
    if (d) {
        uint64_t sg = 1ull << 63;
        switch (op) {
        case 0: return f64_add(f64(a), f64(c)).v;
        case 1: return f64_sub(f64(a), f64(c)).v;
        case 2: return f64_mul(f64(a), f64(b)).v;
        case 3: return f64_mulAdd(f64(a), f64(b), f64(c)).v;
        case 4: return f64_mulAdd(f64(a), f64(b), f64(c ^ sg)).v;
        case 5: return f64_mulAdd(f64(a ^ sg), f64(b), f64(c)).v;
        default: return f64_mulAdd(f64(a ^ sg), f64(b), f64(c ^ sg)).v;
        }
    } else {
        uint32_t sg = 1u << 31;
        switch (op) {
        case 0: return f32_add(f32(a), f32(c)).v;
        case 1: return f32_sub(f32(a), f32(c)).v;
        case 2: return f32_mul(f32(a), f32(b)).v;
        case 3: return f32_mulAdd(f32(a), f32(b), f32(c)).v;
        case 4: return f32_mulAdd(f32(a), f32(b), f32((uint32_t) c ^ sg)).v;
        case 5: return f32_mulAdd(f32((uint32_t) a ^ sg), f32(b), f32(c)).v;
        default: return f32_mulAdd(f32((uint32_t) a ^ sg), f32(b), f32((uint32_t) c ^ sg)).v;
        }
    }
}

// the operand as the FPU sees it and as SoftFloat must see it
static uint64_t box(int flen, int d, uint64_t v, uint64_t *seen)
{
    *seen = v;
    if (flen == 32 || d) return v;
    if (rn(64) == 0) {   
        uint64_t up = r64() & 0xFFFFFFFF00000000ull;
        if (up == 0xFFFFFFFF00000000ull) up = 0;
        *seen = 0x7FC00000ull;
        return up | v;
    }
    return 0xFFFFFFFF00000000ull | v;
}

// divide (op 0: a / b) and square root (op 1: sqrt a)
static int gen_div(int op, int d, int flen, long n)
{
    fmt_t f = d ? FD : FS;
    for (long i = 0; i < n; i++) {
        uint64_t a = gen(f), b = gen(f);
        uint64_t sg = d ? (1ull << 63) : (1ull << 31);
        if (op == 1 && rn(8) != 0) a &= ~sg;                   // mostly non-negative radicands
        if (op == 0 && rn(8) == 0)                               // near x / x and x / -x
            b = a ^ (rn(2) ? sg : 0) ^ (r64() & 3);
        int rm = (int) rn(5);
        uint64_t ha, hb, sa, sb;
        ha = box(flen, d, a, &sa);
        hb = box(flen, d, b, &sb);
        softfloat_roundingMode = (uint_fast8_t) rm;
        softfloat_exceptionFlags = 0;
        uint64_t r;
        if (d) r = op ? f64_sqrt(f64(sa)).v : f64_div(f64(sa), f64(sb)).v;
        else   r = op ? f32_sqrt(f32(sa)).v : f32_div(f32(sa), f32(sb)).v;
        unsigned fl = softfloat_exceptionFlags & 0x1F;
        if (flen == 64 && !d) r |= 0xFFFFFFFF00000000ull;
        printf("%x %x %x %016llx %016llx %016llx %016llx %02x\n", op, d, rm,
               (unsigned long long) ha, (unsigned long long) hb, 0ull,
               (unsigned long long) r, fl);
    }
    return 0;
}

// an integer operand: random, small, powers of two and neighbours, the 32-bit extremes, values with more than 24 significant bits
static uint32_t gen_int(void)
{
    switch (rn(10)) {
    case 0: return (uint32_t) rn(17) - 8;
    case 1: return 1u << rn(32);
    case 2: return (1u << rn(32)) - 1;
    case 3: return 0x80000000u ^ (uint32_t) rn(4);
    case 4: return 0x7FFFFFFFu - (uint32_t) rn(4);
    case 5: return 0xFFFFFFFFu - (uint32_t) rn(4);
    case 6: return (uint32_t) (r64() | 0x01000001u);          // > 24 significant bits
    default: return (uint32_t) r64() >> rn(32);
    }
}

static uint64_t gen_cvt(fmt_t f)
{
    uint64_t s = r64() & 1, bias = (1ull << (f.ebits - 1)) - 1;
    if (rn(3) == 0) return gen(f);
    int e = (int) rn(38) - 4;                                  // 2^-4 .. 2^33
    uint64_t frac = rand_frac(f);
    if (rn(4) == 0 && e >= 0 && e < f.fbits)                  // x.5 exactly
        frac = (frac & ~((1ull << (f.fbits - e)) - 1)) | (1ull << (f.fbits - e - 1));
    return mk(f, s, bias + e, frac);
}

// the MISC unit
static int gen_misc(int op, int d, int flen, long n)
{
    fmt_t f = d ? FD : FS;
    if (op == 10 && d) { fprintf(stderr, "FMV.W.X is single only\n"); return 2; }
    for (long i = 0; i < n; i++) {
        uint64_t a, b = gen(f);
        uint32_t x = gen_int();
        int rm = (int) rn(5);
        if (op == 11 || op == 12) a = gen_cvt(f);
        else if (op == 15) a = d ? gen(FS) : gen(FD);          // the source format
        else a = gen(f);
        if ((op == 3 || op == 4 || op >= 5 && op <= 7) && rn(6) == 0)
            b = a ^ (rn(2) ? (d ? (1ull << 63) : (1ull << 31)) : 0); // equal, or +-0, -x
        uint64_t ha, hb, sa, sb;
        int srcd = (op == 15) ? !d : d;
        ha = box(flen, srcd, a, &sa);
        hb = box(flen, d, b, &sb);
        softfloat_roundingMode = (uint_fast8_t) rm;
        softfloat_exceptionFlags = 0;
        uint64_t r = 0;
        int fpres = 1;
        uint64_t sg = d ? (1ull << 63) : (1ull << 31);
        switch (op) {
        case 0: case 1: case 2: {                              // sign injection
            uint64_t sbit = (op == 0) ? (sb & sg) : (op == 1) ? (~sb & sg) : ((sa ^ sb) & sg);
            r = (sa & ~sg) | sbit;
            break; }
        case 3: r = d ? f64_min(f64(sa), f64(sb)).v : f32_min(f32(sa), f32(sb)).v; break;
        case 4: r = d ? f64_max(f64(sa), f64(sb)).v : f32_max(f32(sa), f32(sb)).v; break;
        case 5: r = d ? f64_eq(f64(sa), f64(sb)) : f32_eq(f32(sa), f32(sb)); fpres = 0; break;
        case 6: r = d ? f64_lt(f64(sa), f64(sb)) : f32_lt(f32(sa), f32(sb)); fpres = 0; break;
        case 7: r = d ? f64_le(f64(sa), f64(sb)) : f32_le(f32(sa), f32(sb)); fpres = 0; break;
        case 8: r = d ? f64_classify(f64(sa)) : f32_classify(f32(sa)); fpres = 0; break;
        case 9: r = (uint32_t) ha; fpres = 0; break;           // the raw low 32 bits
        case 10: r = x; break;
        case 11: r = (uint32_t) (d ? f64_to_i32(f64(sa), (uint_fast8_t) rm, true)
                                   : f32_to_i32(f32(sa), (uint_fast8_t) rm, true)); fpres = 0; break;
        case 12: r = (uint32_t) (d ? f64_to_ui32(f64(sa), (uint_fast8_t) rm, true)
                                   : f32_to_ui32(f32(sa), (uint_fast8_t) rm, true)); fpres = 0; break;
        case 13: r = d ? i32_to_f64((int32_t) x).v : i32_to_f32((int32_t) x).v; break;
        case 14: r = d ? ui32_to_f64(x).v : ui32_to_f32(x).v; break;
        default: r = d ? f32_to_f64(f32(sa)).v : f64_to_f32(f64(sa)).v; break;
        }
        unsigned fl = softfloat_exceptionFlags & 0x1F;
        if (fpres && flen == 64 && !d) r = (r & 0xFFFFFFFFull) | 0xFFFFFFFF00000000ull;
        if (!fpres) r &= 0xFFFFFFFFull;
        printf("%x %x %x %016llx %016llx %016llx %016llx %02x\n", op, d, rm,
               (unsigned long long) ha, (unsigned long long) hb, (unsigned long long) x,
               (unsigned long long) r, fl);
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 7 || (strcmp(argv[1], "fma") && strcmp(argv[1], "div") && strcmp(argv[1], "misc"))) {
        fprintf(stderr, "usage: fp_vecgen fma|div|misc <op> <fmt 0|1> <flen 32|64> <count> <seed>\n");
        return 2;
    }
    int op = atoi(argv[2]), d = atoi(argv[3]), flen = atoi(argv[4]);
    long n = atol(argv[5]);
    rs ^= (uint64_t) atoll(argv[6]) * 0x9E3779B97F4A7C15ull;
    if (rs == 0) rs = 1;
    fmt_t f = d ? FD : FS;
    softfloat_detectTininess = softfloat_tininess_afterRounding;
    if (!strcmp(argv[1], "div")) return gen_div(op, d, flen, n);
    if (!strcmp(argv[1], "misc")) return gen_misc(op, d, flen, n);
    for (long i = 0; i < n; i++) {
        uint64_t a = gen(f), b = gen(f), c = gen(f);
        int rm = (int) rn(5);
        // correlated operands for the add-type paths
        unsigned k = rn(8);
        if (k == 0 && op != 2) {            // c ~ -(a*b)
            softfloat_roundingMode = (uint_fast8_t) rn(5);
            uint64_t p = (op <= 1) ? a : fma_ref(2, d, a, b, 0);
            uint64_t sg = d ? (1ull << 63) : (1ull << 31);
            c = p ^ ((op == 0 || op == 3 || op == 6) ? sg : 0);
            if (rn(2)) c ^= (r64() & 7);      
        } else if (k == 1 && op != 2) {  
            uint64_t p = (op <= 1) ? a : fma_ref(2, d, a, b, 0);
            int sh = (int) rn(2 * (f.fbits + 8)) - (f.fbits + 8);
            uint64_t e = (p >> f.fbits) & emaxf(f);
            int64_t ne = (int64_t) e + sh;
            if (ne > 0 && ne < (int64_t) emaxf(f))
                c = (p & ~(emaxf(f) << f.fbits)) | ((uint64_t) ne << f.fbits);
            c ^= r64() & 3;
        }
        uint64_t ha, hb, hc, sa, sb, sc;
        ha = box(flen, d, a, &sa);
        hb = box(flen, d, b, &sb);
        hc = box(flen, d, c, &sc);
        softfloat_roundingMode = (uint_fast8_t) rm;
        softfloat_exceptionFlags = 0;
        uint64_t r = fma_ref(op, d, sa, sb, sc);
        unsigned fl = softfloat_exceptionFlags & 0x1F;
        if (flen == 64 && !d) r |= 0xFFFFFFFF00000000ull;
        printf("%x %x %x %016llx %016llx %016llx %016llx %02x\n", op, d, rm,
               (unsigned long long) ha, (unsigned long long) hb, (unsigned long long) hc,
               (unsigned long long) r, fl);
    }
    return 0;
}
