/*
Copyright 2018 Embedded Microprocessor Benchmark Consortium (EEMBC)

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.

Original Author: Shay Gal-on
*/
#include "coremark.h"
#include "core_portme.h"

#if VALIDATION_RUN
volatile ee_s32 seed1_volatile = 0x3415;
volatile ee_s32 seed2_volatile = 0x3415;
volatile ee_s32 seed3_volatile = 0x66;
#endif
#if PERFORMANCE_RUN
volatile ee_s32 seed1_volatile = 0x0;
volatile ee_s32 seed2_volatile = 0x0;
volatile ee_s32 seed3_volatile = 0x66;
#endif
#if PROFILE_RUN
volatile ee_s32 seed1_volatile = 0x8;
volatile ee_s32 seed2_volatile = 0x8;
volatile ee_s32 seed3_volatile = 0x8;
#endif
volatile ee_s32 seed4_volatile = ITERATIONS;
volatile ee_s32 seed5_volatile = 0;

#ifndef CLOCKS_PER_SEC
#define CLOCKS_PER_SEC 100000000u
#endif

CORETIMETYPE
barebones_clock(void)
{
    ee_u32 c;
    __asm__ volatile("csrr %0, mcycle" : "=r"(c));
    return c;
}
#define GETMYTIME(_t)              (*_t = barebones_clock())
#define MYTIMEDIFF(fin, ini)       ((fin) - (ini))
#define TIMER_RES_DIVIDER          1
#define SAMPLE_TIME_IMPLEMENTATION 1
#define EE_TICKS_PER_SEC           (CLOCKS_PER_SEC / TIMER_RES_DIVIDER)

static CORETIMETYPE start_time_val, stop_time_val;

void
start_time(void)
{
    GETMYTIME(&start_time_val);
}
void
stop_time(void)
{
    GETMYTIME(&stop_time_val);
}
CORE_TICKS
get_time(void)
{
    CORE_TICKS elapsed
        = (CORE_TICKS)(MYTIMEDIFF(stop_time_val, start_time_val));
    return elapsed;
}
secs_ret
time_in_secs(CORE_TICKS ticks)
{
    secs_ret retval = ((secs_ret)ticks) / (secs_ret)EE_TICKS_PER_SEC;
    return retval;
}

ee_u32 default_num_contexts = 1;

#ifdef BOARD
#define MMIO_LED (*(volatile unsigned int *)0x40000008u)
void board_console_init(void);
#endif

void
portable_init(core_portable *p, int *argc, char *argv[])
{
    (void)argc;
    (void)argv;
#ifdef BOARD
    board_console_init();
    MMIO_LED = 0x4u;
    ee_printf("EEMBC CoreMark on the riscv-cpu RV32IM core, PYNQ-Z2 @ 100 MHz\n");
    ee_printf("Running %d iterations (about %d s: LD2 on), LD3 = done...\n\n",
              (int)ITERATIONS, (int)(ITERATIONS / 290));
#endif
    if (sizeof(ee_ptr_int) != sizeof(ee_u8 *))
        ee_printf("ERROR! Please define ee_ptr_int to a type that holds a "
                  "pointer!\n");
    if (sizeof(ee_u32) != 4)
        ee_printf("ERROR! Please define ee_u32 to a 32b unsigned type!\n");
    p->portable_id = 1;
}
void
portable_fini(core_portable *p)
{
    p->portable_id = 0;
#ifdef BOARD
    {
        unsigned long long n = (unsigned long long)ITERATIONS, t = get_time();
        unsigned long long ips  = (n * 100000000000ull + t / 2u) / t;
        unsigned long long cmhz = (n * 1000000000ull + t / 2u) / t;
        ee_printf("Exact: %u.%03u iterations/s = %u.%03u CoreMark/MHz (at 100 MHz)\n",
                  (unsigned)(ips / 1000u), (unsigned)(ips % 1000u),
                  (unsigned)(cmhz / 1000u), (unsigned)(cmhz % 1000u));
    }
    MMIO_LED = 0xCu;
#endif
}

void *
memset(void *d, int c, unsigned int n)
{
    unsigned char *p = d;
    while (n--)
        *p++ = (unsigned char)c;
    return d;
}
void *
memcpy(void *d, const void *s, unsigned int n)
{
    unsigned char *p = d;
    const unsigned char *q = s;
    while (n--)
        *p++ = *q++;
    return d;
}
