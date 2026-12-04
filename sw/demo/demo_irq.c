#include "demo.h"

static volatile uint32_t presses[3];
static volatile uint32_t traps;
static volatile uint32_t log_row = 10;

static const uint32_t palette[4] = {
    0xFFFFFF,
    0x00FF00,
    0xFFFF00,
    0x00FFFF
};
static volatile uint32_t pal_idx;
static cpi_meter cpi;

static __attribute__((used, noinline)) void irq_body(void) {
    uint32_t pend = MMIO_IRQ & 0x3Fu;
    traps++;

    if (pend & 0x1u) {
        pal_idx = (pal_idx + 1u) & 3u;
        MMIO_FG = palette[pal_idx];
        presses[0]++;
    }
    if (pend & 0x2u) {
        presses[1]++;
        char num[12];
        vid_puts(log_row, 0, "BUTTON 1 PRESS #");
        u32_dec(presses[1], num);
        vid_puts(log_row, 16, num);
        log_row = (log_row < 28u) ? log_row + 1u : 10u;
    }
    if (pend & 0x4u) {
        presses[2]++;
        __asm__ volatile ("csrw mcycle, zero; csrw minstret, zero");
    }
    MMIO_IRQ = pend;
}

static __attribute__((naked, aligned(4))) void irq_entry(void) {
    __asm__ volatile (
        "addi sp, sp, -64\n"
        "sw ra, 0(sp)\n  sw t0, 4(sp)\n  sw t1, 8(sp)\n  sw t2, 12(sp)\n"
        "sw a0, 16(sp)\n sw a1, 20(sp)\n sw a2, 24(sp)\n sw a3, 28(sp)\n"
        "sw a4, 32(sp)\n sw a5, 36(sp)\n sw a6, 40(sp)\n sw a7, 44(sp)\n"
        "sw t3, 48(sp)\n sw t4, 52(sp)\n sw t5, 56(sp)\n sw t6, 60(sp)\n"
        "call irq_body\n"
        "lw ra, 0(sp)\n  lw t0, 4(sp)\n  lw t1, 8(sp)\n  lw t2, 12(sp)\n"
        "lw a0, 16(sp)\n lw a1, 20(sp)\n lw a2, 24(sp)\n lw a3, 28(sp)\n"
        "lw a4, 32(sp)\n lw a5, 36(sp)\n lw a6, 40(sp)\n lw a7, 44(sp)\n"
        "lw t3, 48(sp)\n lw t4, 52(sp)\n lw t5, 56(sp)\n lw t6, 60(sp)\n"
        "addi sp, sp, 64\n"
        "mret\n");
}

static const char *dispname[4] = {
    "MCYCLE  ", "MINSTRET", "CPI     ", "TRAPS   "
};

int main(void) {
    vid_clear();
    vid_puts(0, 0, "LENAS CPU - LIVE COUNTERS");
    vid_puts(1, 0, "BTN0 COLOR  BTN1 LOG  BTN2 ZERO  SW=DISPLAY");

    __asm__ volatile ("csrw mtvec, %0" :: "r"(irq_entry));
    __asm__ volatile ("csrw mie, %0"   :: "r"(1u << 11));
    __asm__ volatile ("csrsi mstatus, 8");

    char num[12];
    for (;;) {
        uint32_t sel = (MMIO_IRQ >> 16) & 3u;
        uint32_t c100 = cpi_update(&cpi);
        switch (sel) {
            case 0:  u32_dec(rd_mcycle(), num);   break;
            case 1:  u32_dec(rd_minstret(), num); break;
            case 2:  cpi_str(c100, num);          break;
            default: u32_dec(traps, num);         break;
        }
        vid_puts(3, 0, "SHOWING ");
        vid_puts(3, 8, dispname[sel]);
        vid_puts_pad(3, 18, num, 10);

        vid_puts(5, 0, "PRESSES B0/B1/B2: ");
        u32_dec(presses[0], num); vid_puts(5, 18, num);
        vid_putc(5, 21, '/');
        u32_dec(presses[1], num); vid_puts(5, 22, num);
        vid_putc(5, 25, '/');
        u32_dec(presses[2], num); vid_puts(5, 26, num);

        MMIO_LED = (uint32_t)(0x4u | (pal_idx & 3u)) << 2;

#ifdef SIM
        if (traps >= 3u) return 0;
#endif
    }
}
