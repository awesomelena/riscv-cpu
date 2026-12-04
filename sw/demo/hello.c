#include "demo.h"

static volatile int acc[64];
static int workload(void) {
    int s = 0;
    for (int i = 0; i < 64; i++) acc[i] = i * 3 + 1;
    for (int r = 0; r < 8; r++)
        for (int i = 0; i < 64; i++)
            if (acc[i] & 1) s += acc[i]; else s -= r;
    return s;
}

int main(void) {
    vid_clear();
    vid_puts(0, 0, "HELLO FROM LENAS CPU");
    vid_puts(1, 0, "RV32IM 5-STAGE @ 100 MHZ");
    MMIO_LED = 0x1;

    uint32_t c0 = rd_mcycle();
    uint32_t i0 = rd_minstret();
    volatile int r = workload();
    (void)r;
    uint32_t cycles = rd_mcycle() - c0;
    uint32_t instrs = rd_minstret() - i0;

    uint32_t cpi100 = instrs ? (cycles * 100u) / instrs : 0;

    char line[40];
    char num[12];
    int p = 0;
    const char *lbl = "CPI = ";
    while (*lbl) line[p++] = *lbl++;
    p += u32_dec(cpi100 / 100u, line + p);
    line[p++] = '.';
    line[p++] = (char)('0' + (cpi100 / 10u) % 10u);
    line[p++] = (char)('0' + cpi100 % 10u);
    line[p] = 0;
    vid_puts(3, 0, line);

    uart_puts("HELLO FROM LENAS CPU - ");
    uart_puts(line);
    uart_puts("\r\n");

    vid_puts(4, 0, "CYCLES ");
    u32_dec(cycles, num);
    vid_puts(4, 8, num);
    vid_puts(4, 20, "INSTR ");
    u32_dec(instrs, num);
    vid_puts(4, 27, num);

    MMIO_LED = 0x3;

#ifdef SIM
    return 0;
#else
    for (;;) {
        u32_dec(rd_mcycle(), num);
        vid_puts(5, 0, "MCYCLE ");
        vid_puts_pad(5, 8, num, 10);
    }
#endif
}
